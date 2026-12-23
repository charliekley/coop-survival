class_name DroneService
extends WorldService
## The Petrel recon drone: launching, flying, coming home, charging, and the tags it leaves on the chart.
## Lives as `world.power.drones` (child node "Drones" of PowerService, which forwards the hooks and saves it).
##
## The host decides everything but the motion of a drone somebody is flying; that comes from the pilot's
## client and is checked here (docs/design/DRONE.md "Authority"). A drone is either one item in one
## inventory or one entity in the world, never both.

signal drone_registered(drone: Drone)
## Local client: the local player took or gave up the controls (null).
signal local_drone_changed(drone: Drone)
## Every peer: the tags changed.
signal tags_changed

enum Tag { DEPOSIT, CREATURE, HAZARD }

const CONFIG_PATH := "res://data/config/drone.tres"
const TOOL_KIND := "drone"
const FULL_CELL := "power_cell"
const EMPTY_CELL := "power_cell_empty"
## Creatures know a drone by this key in the player snapshots.
const SNAP_PREFIX := "drone:"
const LAUNCH_AHEAD := 1.3
const LAUNCH_HEIGHT := 1.7
const EYE_HEIGHT := 1.6
const TELEMETRY_S := 0.25
const CHARGE_TICK_S := 1.0
const SIGNAL_SAMPLES := 8
const HAZARD_VENT := "vent"
const HAZARD_THIN_AIR := "thin_air"
const HAZARD_CAVE := "cave"
const HAZARD_NAMES: Dictionary = {HAZARD_VENT: "Vent heat", HAZARD_THIN_AIR: "Thin air", HAZARD_CAVE: "Cave"}
const HAZARD_SPACING := 90.0
const GUST_DIR := Vector3(0.95, 0.0, 0.31)
const REST_RINGS := 10
const REST_STEP := 2.5
const REST_ANGLES := 8
const REST_NORMAL_Y := 0.8
const MAX_SAVED := 64
const NONE: Array[Drone] = []
const STALL_STEP := 0.005
const STALL_S := 1.0
## WeatherSpec.wind of the badlands gale: what `gale_push` is meant for.
const GALE_WIND := 0.7

var config: DroneConfig
var container: Node3D
## [{"kind": Tag, "id": String, "pos": Vector3, "left": float seconds, "ref": int}] on every peer; crew-wide.
var tags: Array[Dictionary] = []
## Every peer: counts lists that grew, for the pilot's tone.
var tags_added: int = 0
var _drones: Dictionary = {}   # entity id -> Drone
## Host. entity id -> {"budget", "rise", "time", "lost", "threat", "survey", "tele", "home", "flight", "stuck", "tries", "near", "climb", "down", "said"}
var _track: Dictionary = {}
var _pending: Dictionary = {}
var _fill: Dictionary = {}     # player key -> joules waiting for the next 5 % step
var _send_wait: float = 0.0
var _relay_wait: float = 0.0
var _charge_wait: float = 0.0
var _clock: float = 0.0
var _local_id: int = 0


func _init() -> void:
	config = load(CONFIG_PATH) as DroneConfig
	if config == null:
		config = DroneConfig.new()


func _ready() -> void:
	container = world.make_entity_container("Drones", _spawn_drone)


func on_world_configured() -> void:
	if not world.survival.player_died.is_connected(_on_player_died):
		world.survival.player_died.connect(_on_player_died)


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id == multiplayer.get_unique_id():
		return
	for d: Drone in get_drones():
		_cl_state.rpc_id(info.peer_id, d.entity_id, d.state, d.pilot_key, d.epoch, d.net_pos, d.net_yaw, d.charge, d.failed, d.lamp)
	_cl_tags.rpc_id(info.peer_id, _pack_tags(), false)


## Called before PlayerService forgets the player: the drone flies to where they stood and waits there.
func on_peer_left(info: PlayerInfo) -> void:
	server_release(info.player_key)
	_fill.erase(info.player_key)


# --- Save (inside PowerService's section) --------------------------------------------------------------

## A drone in the air is saved lying beside its owner: nobody holds the controls when a world loads.
func serialize() -> Dictionary:
	var list: Array = []
	for d: Drone in get_drones():
		var pos := d.net_pos
		if d.in_air():
			pos = find_rest(_home_of(d))
		list.append({"owner": d.owner_key, "pos": Codec.v3(pos), "yaw": d.net_yaw, "charge": d.charge, "failed": d.failed and not d.in_air()})
	var seen: Array = []
	for t: Dictionary in tags:
		if int(t["kind"]) != Tag.CREATURE:
			seen.append([int(t["kind"]), str(t["id"]), Codec.v3(t["pos"]), float(t["left"]), int(t["ref"])])
	return {"drones": list, "tags": seen}


func deserialize(data: Dictionary) -> void:
	if not is_server():
		return
	var list: Variant = data.get("drones", [])
	if list is Array:
		for e: Variant in (list as Array).slice(0, MAX_SAVED):
			if not e is Dictionary:
				continue
			var d := e as Dictionary
			var pos := Codec.to_v3(d.get("pos"), Vector3.INF)
			if not pos.is_finite() or not _is_good(pos):
				pos = find_rest(pos if pos.is_finite() else world.environment.get_spawn_point())
			_spawn({"owner": str(d.get("owner", "")), "pilot": "", "state": Drone.State.GROUNDED, "pos": pos, "yaw": float(d.get("yaw", 0.0)),
				"charge": float(d.get("charge", 1.0)), "failed": bool(d.get("failed", false))})
	tags.clear()
	var seen: Variant = data.get("tags", [])
	if seen is Array:
		for row: Variant in (seen as Array).slice(0, config.max_tags):
			if row is Array and (row as Array).size() == 5:
				var at := Codec.to_v3(row[2], Vector3.INF)
				if at.is_finite():
					tags.append({"kind": clampi(int(row[0]), 0, Tag.HAZARD), "id": str(row[1]), "pos": at, "left": float(row[3]), "ref": int(row[4])})


# --- Registry -------------------------------------------------------------------------------------------

func _spawn(data: Dictionary) -> Drone:
	data["id"] = world.new_entity_id()
	var spawner: MultiplayerSpawner = container.get_meta("spawner")
	return spawner.spawn(data) as Drone


func _spawn_drone(data: Dictionary) -> Node:
	var d := Drone.new()
	d.setup(world, data)
	return d


func register(d: Drone) -> void:
	_drones[d.entity_id] = d
	if is_server():
		_track[d.entity_id] = {"budget": 0.0, "rise": 0.0, "time": _clock, "lost": 0.0, "threat": 0.0, "survey": 0.0, "tele": 0.0,
			"home": d.net_pos, "flight": 0.0, "stuck": 0.0, "tries": 0, "near": INF, "climb": 0.0, "down": _clock, "said": ""}
	if _pending.has(d.entity_id):
		var late: Array = _pending[d.entity_id]
		_pending.erase(d.entity_id)
		_cl_state.callv(late)
	else:
		_check_local(d)
	drone_registered.emit(d)


func unregister(d: Drone) -> void:
	if _drones.get(d.entity_id) != d:
		return
	_drones.erase(d.entity_id)
	_track.erase(d.entity_id)
	if _local_id == d.entity_id:
		_let_go()


func get_drone(entity_id: int) -> Drone:
	var d: Variant = _drones.get(entity_id)
	return d as Drone if is_instance_valid(d) else null


func get_drones() -> Array[Drone]:
	var out: Array[Drone] = []
	for id: int in _drones:
		if is_instance_valid(_drones[id]) and not (_drones[id] as Drone).is_queued_for_deletion():
			out.append(_drones[id])
	return out


func flown_by(player_key: String) -> Drone:
	if player_key == "":
		return null
	for id: int in _drones:
		var d := get_drone(id)
		if d != null and d.pilot_key == player_key and d.state == Drone.State.PILOTED:
			return d
	return null


## The drone the local player is looking through, or null.
func get_local_drone() -> Drone:
	return get_drone(_local_id)


# --- Launching ------------------------------------------------------------------------------------------

func request_launch(slot: int) -> void:
	_srv_launch.rpc_id(1, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_launch(slot: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_launch(key, slot)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


## Server: throws the drone in `slot` into the air and gives the player its controls. "" or why not.
func server_launch(key: String, slot: int) -> String:
	var player := world.players.get_player_by_key(key) if key != "" else null
	var inv := world.inventory.get_player_inventory(key)
	if not is_server() or player == null or inv == null or world.survival.is_dead(key):
		return "Not now"
	var item_id := str(inv.get_slot(slot).get("id", "")) if slot >= 0 and slot < inv.size() else ""
	if not DroneCharge.is_drone(item_id):
		return "Hold the drone first"
	if player.is_riding():
		return "Get out first"
	if flown_by(key) != null:
		return "One at a time"
	if get_drones().size() >= config.max_drones:
		return "Too many drones out already"
	var charge := DroneCharge.percent_of(item_id) / 100.0
	if charge < config.min_launch:
		return "Battery flat. Stand by a powered base, or press %s with a power cell" % ControlsList.keys_for("rotate_piece")
	var at := _launch_spot(player)
	if not at.is_finite():
		return "No room to launch here"
	inv.take_slot(slot, 1)
	world.inventory.server_changed(inv.inventory_id)
	var d := _spawn({"owner": key, "pilot": key, "state": Drone.State.PILOTED, "pos": at, "yaw": player.rotation.y, "charge": charge})
	if d == null:
		world.inventory.server_give(key, item_id, 1)
		return "Not now"
	_refill_budget(d)
	_track[d.entity_id]["home"] = player.global_position
	return ""


## Clear air in front of the player, or straight above them.
func _launch_spot(player: Player) -> Vector3:
	var feet := player.global_position
	var ahead := -player.global_basis.z
	var hull := VehicleTuning.new()
	hull.hull_size = config.hull_size
	var probe := VehicleProbe.new(world, player, hull)
	var eye := feet + Vector3.UP * EYE_HEIGHT
	for at: Vector3 in [eye + ahead * LAUNCH_AHEAD, feet + Vector3.UP * LAUNCH_HEIGHT + ahead * LAUNCH_AHEAD * 0.7, feet + Vector3.UP * (LAUNCH_HEIGHT + 0.8)]:
		if not probe.inside_map(at, config.map_margin) or at.y < probe.terrain_height(at.x, at.z) + config.ground_clearance:
			continue
		var pose := Transform3D(Basis(Vector3.UP, player.rotation.y), at + Vector3.UP * config.hull_size.y * 0.5)
		if not probe.hull_blocked(pose) and probe.clear_line(eye, at):
			return at
	return Vector3.INF


## Puts a charged power cell into the held drone and hands back the empty one.
func request_swap_cell(slot: int) -> void:
	_srv_swap_cell.rpc_id(1, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_swap_cell(slot: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_swap_cell(key, slot)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


func server_swap_cell(key: String, slot: int) -> String:
	var inv := world.inventory.get_player_inventory(key)
	if not is_server() or inv == null or world.survival.is_dead(key) or slot < 0 or slot >= inv.size():
		return "Not now"
	var item_id := str(inv.get_slot(slot).get("id", ""))
	if not DroneCharge.is_drone(item_id):
		return "Hold the drone first"
	if DroneCharge.percent_of(item_id) >= 100:
		return "The battery is already full"
	if not world.inventory.server_take(inv.inventory_id, {FULL_CELL: 1}):
		return "Needs a charged power cell"
	inv.set_slot(slot, DroneCharge.ITEM, 1)
	world.inventory.server_changed(inv.inventory_id)
	world.inventory.server_give(key, EMPTY_CELL, 1)
	return ""


# --- Controls ------------------------------------------------------------------------------------------

## Local pilot: hands off, back in the own body at once. The host sends the drone home.
func request_release() -> void:
	var d := get_local_drone()
	if d == null:
		return
	d.released = true
	d.take_motion()
	_let_go()
	_srv_release.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _srv_release() -> void:
	if is_server():
		server_release(sender_key())


## Server: takes the controls from a player; the drone comes back on its own.
func server_release(key: String, reason: String = "") -> void:
	var d := flown_by(key)
	if not is_server() or d == null:
		return
	if reason != "":
		world.building.server_notify(key, reason)
	_start_return(d)


func request_lamp() -> void:
	_srv_lamp.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _srv_lamp() -> void:
	var d := flown_by(sender_key()) if is_server() else null
	if d != null:
		_cl_lamp.rpc(d.entity_id, not d.lamp and d.charge > 0.0)


@rpc("authority", "call_local", "reliable")
func _cl_lamp(entity_id: int, on: bool) -> void:
	var d := get_drone(entity_id)
	if d != null:
		d.lamp = on


## Local: whether this peer's player should be looking through `d` now.
func _check_local(d: Drone) -> void:
	if d.is_flown_here():
		if _local_id != d.entity_id:
			var player := world.get_local_player()
			if player == null:
				return
			_local_id = d.entity_id
			player.enter_remote(d)
			local_drone_changed.emit(d)
	elif _local_id == d.entity_id:
		_let_go()


func _let_go() -> void:
	_local_id = 0
	if multiplayer == null:
		return  # the whole session is going away
	var player := world.get_local_player() if is_instance_valid(world) and world.players != null else null
	if player != null:
		player.leave_remote()
	local_drone_changed.emit(null)


func _on_player_died(player_key: String, _cause: String = "") -> void:
	server_release(player_key)


# --- State ----------------------------------------------------------------------------------------------

## Server: a new state on every peer. Bumps the epoch, so packets of the old pilot die on the way.
func _set_state(d: Drone, state: int, pilot: String = "") -> void:
	_cl_state.rpc(d.entity_id, state, pilot, d.epoch + 1, d.net_pos, d.net_yaw, d.charge, d.failed, d.lamp and state == Drone.State.PILOTED)


@rpc("authority", "call_local", "reliable")
func _cl_state(entity_id: int, state: int, pilot: String, epoch: int, pos: Vector3, yaw: float, charge: float, failed: bool, lamp: bool) -> void:
	var d := get_drone(entity_id)
	if d == null:
		_pending[entity_id] = [entity_id, state, pilot, epoch, pos, yaw, charge, failed, lamp]
		return
	var had := d.owns_motion()
	d.state = state
	d.pilot_key = pilot
	d.epoch = epoch
	d.charge = charge
	d.failed = failed
	d.lamp = lamp
	d.released = false
	if d.owns_motion() and not had:
		if not is_server():
			d.net_pos = pos
			d.net_yaw = yaw
		d.take_motion()
	elif not d.owns_motion() and not is_server():
		d.receive_state(pos, yaw, d.net_pitch, Vector3.ZERO if state == Drone.State.GROUNDED else d.net_velocity, false)
	d.refresh()
	_check_local(d)


## Server: puts a drone somewhere on every peer, its pilot included.
func server_jump(d: Drone, pos: Vector3, yaw: float) -> void:
	_refill_budget(d)
	_cl_jump.rpc(d.entity_id, pos, yaw, d.epoch + 1)


@rpc("authority", "call_local", "reliable")
func _cl_jump(entity_id: int, pos: Vector3, yaw: float, epoch: int) -> void:
	var d := get_drone(entity_id)
	if d != null:
		d.epoch = epoch
		d.jump_to(pos, yaw)


func _refill_budget(d: Drone) -> void:
	var t: Dictionary = _track[d.entity_id]
	t["budget"] = (config.boost_speed + config.storm_push) * config.burst_seconds
	t["rise"] = config.rise_speed * config.burst_seconds
	t["time"] = _clock


# --- Motion ----------------------------------------------------------------------------------------------

## Pilot's client, every physics step.
func local_flown(d: Drone, delta: float) -> void:
	_send_wait -= delta
	if _send_wait > 0.0:
		return
	_send_wait = 1.0 / config.send_rate
	if is_server():
		_track[d.entity_id]["time"] = _clock
		_relay(d, 1)
	else:
		_srv_motion.rpc_id(1, d.entity_id, d.epoch, d.motor.position, d.motor.yaw, d.pitch, d.motor.velocity, d.motor.boost)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _srv_motion(entity_id: int, epoch: int, pos: Vector3, yaw: float, pitch: float, velocity: Vector3, boosting: bool) -> void:
	if is_server():
		server_motion(sender_key(), entity_id, epoch, pos, yaw, pitch, velocity, boosting)


## Server: checks a pilot's report. Good ones are applied and relayed, bad ones put the drone back.
func server_motion(key: String, entity_id: int, epoch: int, pos: Vector3, yaw: float, pitch: float, velocity: Vector3, boosting: bool) -> bool:
	var d := get_drone(entity_id)
	if d == null or key == "" or d.state != Drone.State.PILOTED or d.pilot_key != key or epoch != d.epoch:
		return false
	if _check_motion(d, pos, yaw, pitch, velocity) != "":
		server_jump(d, d.net_pos, d.net_yaw)
		return false
	d.receive_state(pos, yaw, pitch, velocity, boosting)
	_relay(d, peer_for_key(key))
	return true


func _check_motion(d: Drone, pos: Vector3, yaw: float, pitch: float, velocity: Vector3) -> String:
	if not pos.is_finite() or not is_finite(yaw) or not is_finite(pitch) or not velocity.is_finite():
		return "invalid"
	if absf(yaw) > TAU or absf(pitch) > PI * 0.5 or velocity.length() > DroneMotor.SPEED_LIMIT + 1.0:
		return "invalid"
	if not d.probe.inside_map(pos, config.map_margin - 1.0):
		return "outside the map"
	var ground := d.probe.terrain_height(pos.x, pos.z)
	if pos.y < ground - 0.5:
		return "under the ground"
	# Flying off a cliff leaves it high up for a moment; what counts is that it never climbs up there.
	if pos.y > ground + config.ceiling + 2.0 and pos.y > d.net_pos.y + 0.05:
		return "too high"
	var t: Dictionary = _track[d.entity_id]
	var dt := maxf(0.0, _clock - float(t["time"]))
	var fastest := (config.boost_speed + wind_at(pos).length()) * config.speed_allowance
	var budget := minf(float(t["budget"]) + fastest * dt, fastest * config.burst_seconds)
	var rise := minf(float(t["rise"]) + config.rise_speed * dt, config.rise_speed * config.burst_seconds)
	t["time"] = _clock
	t["budget"] = budget
	t["rise"] = rise
	var moved := Vector2(pos.x - d.net_pos.x, pos.z - d.net_pos.z).length()
	var climbed := maxf(0.0, pos.y - d.net_pos.y)
	if moved > budget:
		return "too fast"
	if climbed > rise:
		return "climbs too fast"
	t["budget"] = budget - moved
	t["rise"] = rise - climbed
	return ""


func _relay(d: Drone, except_peer: int) -> void:
	for peer: int in multiplayer.get_peers():
		if peer != except_peer:
			_cl_motion.rpc_id(peer, d.entity_id, d.epoch, d.net_pos, d.net_yaw, d.net_pitch, d.net_velocity, d.net_boost)


@rpc("authority", "call_remote", "unreliable_ordered")
func _cl_motion(entity_id: int, epoch: int, pos: Vector3, yaw: float, pitch: float, velocity: Vector3, boosting: bool) -> void:
	var d := get_drone(entity_id)
	if d != null and epoch == d.epoch and not d.owns_motion() and d.in_air():
		d.receive_state(pos, yaw, pitch, velocity, boosting)


## Moving air at `pos`: gales and storms push. The same on every peer, give or take a gust.
func wind_at(pos: Vector3) -> Vector3:
	var time := world.time_service
	if time == null or time.weather == null or time.weather.config == null:
		return Vector3.ZERO
	var amounts := time.weather.amounts_at(pos)
	var push := time.storm.intensity() * config.storm_push
	for i in BiomeWeather.BIOMES:
		if amounts[i] > 0.01:
			push = maxf(push, amounts[i] * time.weather.config.biomes[i].wind / GALE_WIND * config.gale_push)
	if push < 0.4 or world.environment.cave_depth(pos.x, pos.z) > 0.0:
		return Vector3.ZERO
	return GUST_DIR * push * (0.72 + 0.28 * sin(_clock * 1.7))


# --- Signal -----------------------------------------------------------------------------------------------

## Link quality 1..0 between the drone and its pilot (0 = no picture). Pure arithmetic on the height grid.
func signal_of(d: Drone) -> float:
	var player := world.players.get_player_by_key(d.pilot_key if d.pilot_key != "" else d.owner_key)
	return signal_between(d.probe, d.global_position, player.global_position) if player != null else 0.0


func signal_between(probe: VehicleProbe, at: Vector3, feet: Vector3) -> float:
	var eye := feet + Vector3.UP * EYE_HEIGHT
	var quality := 1.0 - at.distance_to(eye) / config.signal_range
	var buried := 0
	for i in range(1, SIGNAL_SAMPLES + 1):
		var p := eye.lerp(at, i / float(SIGNAL_SAMPLES + 1))
		if p.y < probe.terrain_height(p.x, p.z) - 0.3:
			buried += 1
	quality -= config.hill_loss * minf(1.0, buried * 2.0 / SIGNAL_SAMPLES)
	if world.environment.cave_depth(at.x, at.z) > 0.0 and world.environment.cave_depth(feet.x, feet.z) <= 0.0:
		quality -= config.cave_loss
	return clampf(quality - weather_loss(at), 0.0, 1.0)


## Link lost to static haze and storms around `at`.
func weather_loss(at: Vector3) -> float:
	var time := world.time_service
	if time == null or time.weather == null:
		return 0.0
	return time.weather.amounts_at(at)[BiomeMap.Biome.BARRENS] * config.static_loss + time.storm.intensity() * config.storm_loss


# --- Server tick --------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured():
		return
	_clock += delta
	if not is_server():
		return
	_relay_wait -= delta
	var relay := _relay_wait <= 0.0
	if relay:
		_relay_wait = 1.0 / config.send_rate
	for d: Drone in (get_drones() if not _drones.is_empty() else NONE):
		if d.state == Drone.State.GROUNDED:
			continue
		_burn(d, delta)
		if d.state == Drone.State.PILOTED:
			_tick_piloted(d, delta)
		elif relay:
			_relay(d, 1)
	_charge_wait -= delta
	if _charge_wait <= 0.0:
		_charge_wait = CHARGE_TICK_S
		for player: Player in world.players.get_all_players():
			_charge_carried(player.player_key, player.global_position, CHARGE_TICK_S)
		_age_tags(CHARGE_TICK_S)
		_watch()


## What the flight costs, and what hot air does to it.
func _burn(d: Drone, delta: float) -> void:
	var at := d.net_pos
	var hot := world.environment.is_near_vent(at, world.survival.config.vent_heat_radius) \
			and at.y - d.probe.terrain_height(at.x, at.z) < config.heat_height
	d.heat = clampf(d.heat + (delta / config.heat_seconds if hot else -delta / config.cool_seconds), 0.0, 1.0)
	if d.state in [Drone.State.FALLING, Drone.State.LANDING]:
		return
	var flat := Vector2(d.net_velocity.x, d.net_velocity.z).length()
	var watts := config.hover_watts + config.cruise_watts * clampf(flat / config.cruise_speed, 0.0, 1.0)
	if d.net_boost and flat > config.cruise_speed:
		watts *= config.boost_mult
	watts *= 1.0 + config.wind_drain * clampf(wind_at(at).length() / maxf(config.storm_push, 0.1), 0.0, 1.0)
	if hot:
		watts *= config.heat_drain_mult
	if d.lamp:
		watts += config.light_watts
	d.charge = maxf(0.0, d.charge - watts * delta / config.capacity)
	if d.heat >= 1.0:
		server_knock_down(d, "Overheated. The drone is down")
	elif d.charge <= 0.0 and not bool(_track[d.entity_id].get("reserve", false)):
		_notify_owner(d, "Drone battery flat. It is setting down")
		d.failed = true
		_set_state(d, Drone.State.LANDING)


func _tick_piloted(d: Drone, delta: float) -> void:
	var t: Dictionary = _track[d.entity_id]
	var player := world.players.get_player_by_key(d.pilot_key)
	if player == null or world.survival.is_dead(d.pilot_key) or player.is_riding():
		_start_return(d)
		return
	t["home"] = player.global_position
	if _clock - float(t["time"]) > config.silence_s:
		d.net_velocity = Vector3.ZERO
	t["lost"] = float(t["lost"]) + delta if signal_between(d.probe, d.net_pos, player.global_position) <= 0.0 else 0.0
	if float(t["lost"]) > config.link_grace_s:
		server_release(d.pilot_key, "Link lost. The drone is flying back")
		return
	t["tele"] = float(t["tele"]) - delta
	if float(t["tele"]) <= 0.0:
		t["tele"] = TELEMETRY_S
		var peer := peer_for_key(d.pilot_key)
		if peer > 1:
			_cl_telemetry.rpc_id(peer, d.entity_id, d.charge, d.heat)
	t["survey"] = float(t["survey"]) - delta
	if float(t["survey"]) <= 0.0:
		t["survey"] = config.survey_interval_s
		_survey(d)


@rpc("authority", "call_remote", "unreliable_ordered")
func _cl_telemetry(entity_id: int, charge: float, heat: float) -> void:
	var d := get_drone(entity_id)
	if d != null:
		d.charge = charge
		d.heat = heat


func _notify_owner(d: Drone, text: String) -> void:
	world.building.server_notify(d.pilot_key if d.pilot_key != "" else d.owner_key, text)


## Server: hit, overheated or otherwise out of the air. It falls and lies there.
func server_knock_down(d: Drone, text: String) -> void:
	if not is_server() or d.state in [Drone.State.FALLING, Drone.State.GROUNDED]:
		return
	_notify_owner(d, text)
	d.failed = true
	_set_state(d, Drone.State.FALLING)


# --- Coming home (server) -------------------------------------------------------------------------------------

func _start_return(d: Drone) -> void:
	var t: Dictionary = _track[d.entity_id]
	t["flight"] = 0.0
	t["stuck"] = 0.0
	t["tries"] = 0
	t["near"] = INF
	t["climb"] = 0.0
	_set_state(d, Drone.State.RETURNING)


## Where the owner is, or was last.
func _home_of(d: Drone) -> Vector3:
	var player := world.players.get_player_by_key(d.owner_key)
	var t: Dictionary = _track.get(d.entity_id, {})
	if player != null and player.global_position.is_finite():
		t["home"] = player.global_position
	return t.get("home", d.net_pos)


## One physics step of a drone nobody flies.
func server_fly(d: Drone, delta: float) -> void:
	match d.state:
		Drone.State.RETURNING:
			_fly_home(d, delta)
		Drone.State.LANDING, Drone.State.FALLING:
			d.motor.wind = Vector3.ZERO
			var before := d.motor.position
			if d.motor.drop(delta, d.state == Drone.State.LANDING):
				_settle(d)
				return
			# Resting on somebody's helmet or an animal's back: it slides off to the ground beside them.
			var t: Dictionary = _track[d.entity_id]
			t["stuck"] = float(t["stuck"]) + delta if before.distance_to(d.motor.position) < STALL_STEP else 0.0
			if float(t["stuck"]) > STALL_S:
				server_jump(d, find_rest(d.motor.position + Vector3(REST_STEP, 0.0, 0.0)), d.motor.yaw)
				_settle(d)


func _fly_home(d: Drone, delta: float) -> void:
	var t: Dictionary = _track[d.entity_id]
	var home := _home_of(d) + Vector3.UP * EYE_HEIGHT
	var m := d.motor
	var to := home - m.position
	var flat := Vector2(to.x, to.z).length()
	t["flight"] = float(t["flight"]) + delta
	var here := to.length() < config.catch_distance
	if here and _hand_back(d):
		return
	if here or float(t["flight"]) > config.return_timeout_s:
		_set_state(d, Drone.State.LANDING)
		return
	# No closer for a while: go up and over, and after a few tries lie down where it is.
	if to.length() < float(t["near"]) - 0.5:
		t["near"] = to.length()
		t["stuck"] = 0.0
	else:
		t["stuck"] = float(t["stuck"]) + delta
	if float(t["stuck"]) > config.stuck_seconds:
		t["stuck"] = 0.0
		t["near"] = INF
		t["tries"] = int(t["tries"]) + 1
		t["climb"] = config.stuck_seconds
		if int(t["tries"]) > config.stuck_tries:
			_set_state(d, Drone.State.LANDING)
			return
	t["climb"] = maxf(0.0, float(t["climb"]) - delta)
	if flat > 0.5:
		m.yaw = lerp_angle(m.yaw, atan2(-to.x, -to.z), 1.0 - exp(-4.0 * delta))
	var dir := Vector3(to.x, 0.0, to.z) / maxf(flat, 0.01)
	var want_y := home.y
	if flat > config.return_height:
		for ahead: float in [0.0, 6.0, 14.0]:
			var p := m.position + dir * minf(ahead, flat)
			want_y = maxf(want_y, d.probe.terrain_height(p.x, p.z) + config.return_height)
	var lift := 1.0 if float(t["climb"]) > 0.0 else clampf((want_y - m.position.y) * 0.8, -1.0, 1.0)
	var local := Basis(Vector3.UP, m.yaw).inverse() * dir
	var pace := clampf(flat / 4.0, 0.15, 1.0)
	m.move = Vector3(local.x * pace, lift, -local.z * pace)
	m.boost = false
	m.wind = wind_at(m.position) * 0.4   # it holds its line better than a hand does
	m.fly(delta)


## Server: back into the owner's backpack. False when they cannot take it now.
func _hand_back(d: Drone) -> bool:
	var player := world.players.get_player_by_key(d.owner_key)
	if player == null or world.survival.is_dead(d.owner_key):
		return false
	return _give(d, d.owner_key)


func _give(d: Drone, key: String) -> bool:
	var id := DroneCharge.make_id(d.charge)
	DroneCharge.ensure(id)
	if world.inventory.server_give(key, id, 1, false) > 0:
		return false
	_remove(d)
	return true


func _remove(d: Drone) -> void:
	unregister(d)
	d.queue_free()


func _settle(d: Drone) -> void:
	var t: Dictionary = _track[d.entity_id]
	t["down"] = _clock
	t["reserve"] = false
	d.heat = 0.0
	if not _is_good(d.motor.position):
		var spot := find_rest(d.motor.position)
		d.motor.place(spot, d.motor.yaw)
		_cl_jump.rpc(d.entity_id, spot, d.motor.yaw, d.epoch + 1)
	d.net_pos = d.motor.position
	d.net_yaw = d.motor.yaw
	_set_state(d, Drone.State.GROUNDED)


func _is_good(pos: Vector3) -> bool:
	var limit := world.environment.get_world_size() * 0.5 - config.map_margin + 0.5
	if not pos.is_finite() or absf(pos.x) > limit or absf(pos.z) > limit:
		return false
	return pos.y >= world.get_height(pos.x, pos.z) - 0.8


## The nearest ground around `from` a person can stand on.
func find_rest(from: Vector3) -> Vector3:
	var limit := world.environment.get_world_size() * 0.5 - config.map_margin - 1.0
	var c := Vector3(clampf(from.x, -limit, limit), 0.0, clampf(from.z, -limit, limit))
	for ring in REST_RINGS:
		for i in (1 if ring == 0 else REST_ANGLES):
			var a := TAU * i / REST_ANGLES
			var x := clampf(c.x + sin(a) * ring * REST_STEP, -limit, limit)
			var z := clampf(c.z + cos(a) * ring * REST_STEP, -limit, limit)
			if world.environment.get_normal_y(x, z) >= REST_NORMAL_Y:
				return Vector3(x, world.get_height(x, z), z)
	return Vector3(c.x, world.get_height(c.x, c.z), c.z)


## Server: anything under the ground, outside the map or invalid is put back beside its owner.
func _watch() -> void:
	for d: Drone in get_drones():
		if _is_good(d.net_pos) and d.motor.velocity.is_finite():
			continue
		var spot := find_rest(_home_of(d))
		server_jump(d, spot, d.net_yaw if is_finite(d.net_yaw) else 0.0)
		d.motor.velocity = Vector3.ZERO
		_set_state(d, Drone.State.GROUNDED)


# --- Picking up and calling back --------------------------------------------------------------------------------

func request_pick_up(entity_id: int) -> void:
	_srv_pick_up.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_pick_up(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_pick_up(key, entity_id)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


func server_pick_up(key: String, entity_id: int) -> String:
	var d := get_drone(entity_id)
	var player := world.players.get_player_by_key(key) if key != "" else null
	if not is_server() or d == null or player == null or world.survival.is_dead(key) or d.state != Drone.State.GROUNDED:
		return ""
	if player.global_position.distance_to(d.global_position) > config.pick_up_reach:
		return "Too far away"
	return "" if _give(d, key) else "Backpack full"


func request_recall(entity_id: int) -> void:
	_srv_recall.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_recall(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_recall(key, entity_id)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


## Server: a drone on the ground flies back to its owner. One that failed first needs a while to restart, and
## then comes home on its reserve whatever the battery says, so it can never be out of reach for good.
func server_recall(key: String, entity_id: int) -> String:
	var d := get_drone(entity_id)
	if not is_server() or d == null or key == "" or d.owner_key != key or world.survival.is_dead(key):
		return "Not now"
	if d.state != Drone.State.GROUNDED:
		return "It is on its way"
	var t: Dictionary = _track[entity_id]
	var wait := config.reboot_s - (_clock - float(t["down"]))
	if d.failed and wait > 0.0:
		return "It is restarting. Ready in %d s" % ceili(wait)
	d.failed = false
	t["reserve"] = true
	d.motor.position.y += config.ground_clearance
	d.net_pos = d.motor.position
	_start_return(d)
	return ""


# --- Charging in the backpack -------------------------------------------------------------------------------------

## Server: a drone in the pack fills beside any powered machine or parked vehicle that can spare the power.
func _charge_carried(key: String, at: Vector3, seconds: float) -> void:
	var inv := world.inventory.get_player_inventory(key)
	if inv == null:
		return
	var slot := -1
	for i in inv.size():
		var percent := DroneCharge.percent_of(str(inv.get_slot(i).get("id", "")))
		if percent >= 0 and percent < 100:
			slot = i
			break
	if slot < 0:
		_fill.erase(key)
		return
	var watts := _draw_power(at, config.charge_watts, seconds)
	if watts <= 0.0:
		return
	var joules := float(_fill.get(key, 0.0)) + watts * seconds
	var step := config.capacity * DroneCharge.STEP / 100.0
	var steps := floori(joules / step)
	_fill[key] = joules - steps * step
	if steps > 0:
		var percent := DroneCharge.percent_of(str(inv.get_slot(slot)["id"])) + steps * DroneCharge.STEP
		inv.set_slot(slot, DroneCharge.make_id(percent / 100.0 + 0.001), 1)
		world.inventory.server_changed(inv.inventory_id)


## Watts found within reach of `at`: spare output of a network first, then a battery bank with enough in it.
func _draw_power(at: Vector3, watts: float, seconds: float) -> float:
	var bank: BatteryMachine = null
	for m: Machine in world.power.get_machines():
		if not is_instance_valid(m) or not m.links_power() or m.global_position.distance_to(at) > config.charge_range:
			continue
		var stats := world.power.get_network_stats(m)
		if float(stats["produced"]) >= float(stats["consumed"]) + watts:
			return watts
		if bank == null:
			for n: Machine in world.power.get_network_machines(m):
				var b := n as BatteryMachine
				if b != null and b.progress > config.bank_floor and b.max_discharge(seconds) > 0.0:
					bank = b
					break
	if bank == null:
		return 0.0
	var w := minf(watts, bank.max_discharge(seconds))
	bank.discharge(w, seconds)
	return w


# --- Creatures (server) ---------------------------------------------------------------------------------------------

## Drones low enough to be noticed, in the shape of player snapshots, so every brain treats them its usual way:
## grazers shy off, hunters stalk them, ambushers go off underneath.
func creature_snapshots() -> Array:
	var out: Array = []
	for id: int in _drones:
		var d := get_drone(id)
		if d == null or not d.in_air() or d.state == Drone.State.FALLING \
				or d.net_pos.y - d.probe.terrain_height(d.net_pos.x, d.net_pos.z) > config.notice_height:
			continue
		out.append({"key": SNAP_PREFIX + str(id), "pos": d.net_pos, "sheltered": world.is_safe_from_creatures(d.net_pos), "dead": false,
			"speed": Vector2(d.net_velocity.x, d.net_velocity.z).length(), "yaw": d.net_yaw, "pitch": 0.0, "flashlight": false,
			"sight": config.notice_share})
	return out


static func is_drone_key(key: String) -> bool:
	return key.begins_with(SNAP_PREFIX)


## CreatureService: something bit at a drone. Whether it can reach that high is decided here.
func server_struck(key: String, from: Vector3) -> void:
	var d := get_drone(int(key.trim_prefix(SNAP_PREFIX)))
	if d != null and d.in_air() and d.net_pos.y - from.y < config.strike_height:
		server_knock_down(d, "Something hit the drone. It is down")


# --- Survey (server) ----------------------------------------------------------------------------------------------------

## Charts the ground below and tags what the camera is pointed at. It never scans, collects or opens anything.
func _survey(d: Drone) -> void:
	world.story.survey_position(d.pilot_key, d.net_pos)
	var changed := false
	var before := tags.size()
	var gathering := world.gathering
	for node_id: int in gathering.minerals_near(d.net_pos, config.deposit_range):
		var pos := gathering.get_node_position(node_id)
		var kind := gathering.get_node_def(node_id).id
		if _merge(Tag.DEPOSIT, kind, pos, config.cluster_radius) or not _sees(d, pos + Vector3.UP * 0.5, config.deposit_range):
			continue
		_add_tag(Tag.DEPOSIT, kind, pos, config.deposit_tag_s, node_id)
		changed = true
	for node: Node3D in world.creatures.get_creature_nodes():
		var c := node as Creature
		# Something that hides stays hidden: the drone sees what an eye would.
		if c == null or not c.is_alive() or c.anim == CreatureAI.Anim.HIDDEN or not _sees(d, c.global_position + Vector3.UP * 0.6, config.creature_range):
			continue
		changed = true
		_drop_tag(c.entity_id, Tag.CREATURE)
		_add_tag(Tag.CREATURE, c.def.id, c.global_position, config.creature_tag_s, c.entity_id)
	for field: Vector3 in world.environment.get_vent_fields():
		if _sees(d, field + Vector3.UP, config.hazard_range):
			changed = _add_hazard(HAZARD_VENT, field) or changed
	var cave := world.environment.get_poi("cave")
	if world.environment.get_poi_names().has("cave") and _sees(d, cave + Vector3.UP * 2.0, config.hazard_range):
		changed = _add_hazard(HAZARD_CAVE, cave) or changed
	if world.environment.get_biome(d.net_pos.x, d.net_pos.z) == BiomeMap.Biome.BARRENS:
		var under := Vector3(d.net_pos.x, world.get_height(d.net_pos.x, d.net_pos.z), d.net_pos.z)
		changed = _add_hazard(HAZARD_THIN_AIR, under) or changed
	if changed:
		_send_tags(tags.size() > before)


## In range, inside the view cone and not behind a hill or a wall.
func _sees(d: Drone, point: Vector3, reach: float) -> bool:
	var eye := d.net_pos + Vector3.UP * 0.1
	var to := point - eye
	var dist := to.length()
	if dist > reach:
		return false
	if dist > 4.0 and d.look_direction().angle_to(to) > deg_to_rad(config.view_degrees):
		return false
	for i in range(1, 6):
		var p := eye.lerp(point, i / 6.0)
		if p.y < d.probe.terrain_height(p.x, p.z) - 0.4:
			return false
	return d.probe.clear_line(eye, point - to / maxf(dist, 0.01) * minf(2.0, dist * 0.5))


func _merge(kind: int, id: String, pos: Vector3, radius: float) -> bool:
	for t: Dictionary in tags:
		if int(t["kind"]) == kind and str(t["id"]) == id and pos.distance_to(t["pos"]) < radius:
			return true
	return false


func _drop_tag(ref: int, kind: int) -> void:
	for i in range(tags.size() - 1, -1, -1):
		if int(tags[i]["ref"]) == ref and int(tags[i]["kind"]) == kind:
			tags.remove_at(i)


func _add_hazard(id: String, pos: Vector3) -> bool:
	if _merge(Tag.HAZARD, id, pos, HAZARD_SPACING if id == HAZARD_THIN_AIR else 5.0):
		return false
	_add_tag(Tag.HAZARD, id, pos, config.deposit_tag_s, 0)
	return true


func _add_tag(kind: int, id: String, pos: Vector3, seconds: float, ref: int) -> void:
	tags.append({"kind": kind, "id": id, "pos": pos, "left": seconds, "ref": ref})
	while tags.size() > config.max_tags:
		tags.remove_at(0)


func _age_tags(seconds: float) -> void:
	var before := tags.size()
	for i in range(tags.size() - 1, -1, -1):
		var t := tags[i]
		t["left"] = float(t["left"]) - seconds
		if float(t["left"]) <= 0.0 or (int(t["kind"]) == Tag.DEPOSIT and int(t["ref"]) > 0 and not world.gathering.is_node_alive(int(t["ref"]))):
			tags.remove_at(i)
	if tags.size() != before:
		_send_tags()


func _pack_tags() -> Array:
	var out: Array = []
	for t: Dictionary in tags:
		out.append([t["kind"], t["id"], t["pos"]])
	return out


func _send_tags(grew: bool = false) -> void:
	tags_added += int(grew)
	tags_changed.emit()
	if not multiplayer.get_peers().is_empty():
		_cl_tags.rpc(_pack_tags(), grew)


@rpc("authority", "call_remote", "reliable")
func _cl_tags(rows: Array, grew: bool) -> void:
	tags_added += int(grew)
	tags.clear()
	for r: Array in rows:
		tags.append({"kind": int(r[0]), "id": str(r[1]), "pos": r[2], "left": 1.0, "ref": 0})
	tags_changed.emit()


## The closest tags within `reach` of `from`, nearest first.
func nearest_tags(from: Vector3, count: int, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Dictionary in tags:
		var dist := from.distance_squared_to(t["pos"])
		if dist > reach * reach:
			continue
		var i := out.size()
		while i > 0 and from.distance_squared_to(out[i - 1]["pos"]) > dist:
			i -= 1
		if i < count:
			out.insert(i, t)
			if out.size() > count:
				out.pop_back()
	return out


## What a tag says to the local player. Animals nobody here has scanned stay unnamed.
func tag_label(t: Dictionary) -> String:
	var id := str(t["id"])
	match int(t["kind"]):
		Tag.DEPOSIT:
			var def := Content.get_resource_node(id)
			return def.display_name if def != null else id.capitalize()
		Tag.CREATURE:
			var def := Content.get_creature(id)
			var known := def != null and world.unlocks != null and world.unlocks.has_scanned_instance(world.local_player_key(), "bio_" + id)
			return def.display_name if known else "Movement"
	return str(HAZARD_NAMES.get(id, id.capitalize()))
