class_name VehicleService
extends WorldService
## Seats, motion, rescue and panel actions of every vehicle. Lives as `world.power.vehicles` (child node
## "Vehicles" of PowerService, which forwards the hooks). RPCs name vehicles by entity id, so a packet for a
## vehicle that has not spawned yet, or is already gone, is simply dropped or kept as pending.
##
## The host decides seats, energy, cargo and hull, and moves empty vehicles. A driver's client moves the one it
## drives and reports it; the host checks every report (docs/design/VEHICLES.md "Authority").

signal vehicle_registered(vehicle: Vehicle)
## Local client: the local player sat down in or left a vehicle (null).
signal local_vehicle_changed(vehicle: Vehicle)

const CONFIG_PATH := "res://data/config/vehicles.tres"
const FULL_CELL := "power_cell"
const EMPTY_CELL := "power_cell_empty"
const ACTION_CELL := "cell"
const ACTION_REPAIR := "repair"
const ACTION_FREE := "free"
const ACTION_LIGHT := "light"
const ACTION_RECALL := "recall"
const ACTION_STEP := "step"
const EXIT_ANGLES: PackedFloat32Array = [-90.0, 90.0, 180.0, 0.0, -135.0, 135.0, -45.0, 45.0]
const SEARCH_ANGLES := 12
const GROUND_LIFT := 0.08
const CELL_FULL_ENOUGH := 0.95

var config: VehicleConfig
var _vehicles: Dictionary = {}   # entity id -> Vehicle
## Host. entity id -> {"budget", "rise", "time", "clear", "bite", "knocks", "calm", "freed", "recalled"}
var _track: Dictionary = {}
var _pending_seats: Dictionary = {}
var _send_wait: float = 0.0
var _watch_wait: float = 0.0
var _clock: float = 0.0
var _local_vehicle_id: int = 0


func _init() -> void:
	config = load(CONFIG_PATH) as VehicleConfig
	if config == null:
		config = VehicleConfig.new()


func on_world_configured() -> void:
	if not world.players.player_spawned.is_connected(_on_player_spawned):
		world.players.player_spawned.connect(_on_player_spawned)
		world.building.piece_placed.connect(_on_pieces_changed.unbind(1))
		world.building.piece_removed.connect(_on_pieces_changed)
		world.survival.player_died.connect(_on_player_died)
		world.survival.player_respawned.connect(_on_player_respawned)
		world.register_shelter_provider(_is_in_cabin)


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id == multiplayer.get_unique_id():
		return
	for v: Vehicle in get_vehicles():
		if v.is_occupied():
			_cl_seats.rpc_id(info.peer_id, v.entity_id, PackedStringArray(v.seats), {})
		if not v.parked or v.is_occupied():
			_cl_jump.rpc_id(info.peer_id, v.entity_id, v.net_pos, v.net_yaw, v.epoch)


## Called before PlayerService records the player's position.
func on_peer_left(info: PlayerInfo) -> void:
	server_unseat(info.player_key, true)


# --- Registry -------------------------------------------------------------------------------------

func register(v: Vehicle) -> void:
	_vehicles[v.entity_id] = v
	if is_server():
		_track[v.entity_id] = {"budget": 0.0, "rise": 0.0, "time": _clock, "clear": v.global_position, "bite": -INF,
			"knocks": 0, "calm": -INF, "freed": -INF, "recalled": -INF}
	if _pending_seats.has(v.entity_id):
		var list: Array[String] = _pending_seats[v.entity_id]
		_pending_seats.erase(v.entity_id)
		_apply_seats(v, list, {})
	vehicle_registered.emit(v)


func unregister(v: Vehicle) -> void:
	if _vehicles.get(v.entity_id) != v:
		return
	# A client may see the vehicle go before the seat message arrives.
	for key: String in v.seats:
		if key != "":
			_stand(key, v, Vector3.INF)
	_vehicles.erase(v.entity_id)
	_track.erase(v.entity_id)


func get_vehicle(entity_id: int) -> Vehicle:
	var v: Variant = _vehicles.get(entity_id)
	return v as Vehicle if is_instance_valid(v) else null


func get_vehicles() -> Array[Vehicle]:
	var out: Array[Vehicle] = []
	for id: int in _vehicles:
		if is_instance_valid(_vehicles[id]):
			out.append(_vehicles[id])
	return out


func vehicle_of(player_key: String) -> Vehicle:
	if player_key == "":
		return null
	for id: int in _vehicles:
		var v := get_vehicle(id)
		if v != null and v.seat_of(player_key) >= 0:
			return v
	return null


func get_local_vehicle() -> Vehicle:
	return get_vehicle(_local_vehicle_id)


func _is_in_cabin(pos: Vector3) -> bool:
	for id: int in _vehicles:
		var v := get_vehicle(id)
		if v != null and v.provides_shelter_at(pos):
			return true
	return false


# --- Seats ----------------------------------------------------------------------------------------

func request_seat(entity_id: int, seat: int = -1) -> void:
	_srv_seat.rpc_id(1, entity_id, seat)


@rpc("any_peer", "call_local", "reliable")
func _srv_seat(entity_id: int, seat: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_seat(key, entity_id, seat)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


## Server: seats a player (seat -1 = the driver's seat or the next free one). "" or the reason why not.
func server_seat(key: String, entity_id: int, seat: int = -1) -> String:
	var v := get_vehicle(entity_id)
	var player := world.players.get_player_by_key(key) if key != "" else null
	if not is_server() or v == null or player == null or world.survival.is_dead(key):
		return "Not now"
	if player.global_position.distance_to(v.global_position) > config.seat_reach:
		return "Too far away"
	if vehicle_of(key) not in [null, v]:
		return "Get out first"
	var target := v.free_seat() if seat < 0 else seat
	if target < 0:
		return "%s is occupied" % v.machine_def.display_name
	if target >= v.seats.size() or (v.seats[target] != "" and v.seats[target] != key):
		return "That seat is taken"
	var list := v.seats.duplicate()
	for i in list.size():
		if list[i] == key:
			list[i] = ""
	list[target] = key
	var t: Dictionary = _track[entity_id]
	t["budget"] = v.tuning.fastest() * config.burst_seconds
	t["rise"] = config.rise_speed
	t["time"] = _clock
	_send_seats(v, list, {})
	_update_parked(v)
	return ""


func request_leave() -> void:
	_srv_leave.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _srv_leave() -> void:
	if not is_server():
		return
	var key := sender_key()
	var v := vehicle_of(key)
	if v == null:
		return
	if v.get_driver() != key and v.get_speed() > v.tuning.exit_speed:
		world.building.server_notify(key, "Wait until it stops")
		return
	server_unseat(key)


## Server: takes a player out of whatever they sit in: on their feet in the cabin if it has one, else on
## clear ground beside it (`outside` always does that).
func server_unseat(key: String, outside: bool = false) -> void:
	var v := vehicle_of(key)
	if not is_server() or v == null:
		return
	var out := Vector3.INF if outside or v.get_speed() > v.tuning.exit_speed else v.get_cabin_exit(v.seat_of(key))
	if not out.is_finite():
		out = find_exit(v, v.seat_of(key))
	var list := v.seats.duplicate()
	list[v.seat_of(key)] = ""
	_send_seats(v, list, {key: out})
	_update_parked(v)


## Server: everybody out (the vehicle is about to go).
func server_clear_seats(v: Vehicle) -> void:
	if not is_server() or not v.is_occupied():
		return
	var exits := {}
	for i in v.seats.size():
		if v.seats[i] != "":
			exits[v.seats[i]] = find_exit(v, i)
	var list := v.seats.duplicate()
	list.fill("")
	_send_seats(v, list, exits)


func _send_seats(v: Vehicle, list: Array[String], exits: Dictionary) -> void:
	_cl_seats.rpc(v.entity_id, PackedStringArray(list), exits)


@rpc("authority", "call_local", "reliable")
func _cl_seats(entity_id: int, keys: PackedStringArray, exits: Dictionary) -> void:
	var list: Array[String] = []
	list.assign(keys)
	var v := get_vehicle(entity_id)
	if v == null:
		_pending_seats[entity_id] = list
		return
	_apply_seats(v, list, exits)


func _apply_seats(v: Vehicle, list: Array[String], exits: Dictionary) -> void:
	var before := v.seats.duplicate()
	v.apply_seats(list)
	for key: String in before:
		if key != "" and v.seat_of(key) < 0:
			_stand(key, v, exits.get(key, Vector3.INF))
	for i in v.seats.size():
		if v.seats[i] != "":
			_sit(v.seats[i], v, i)


func _sit(key: String, v: Vehicle, seat: int) -> void:
	var player := world.players.get_player_by_key(key)
	if player == null:
		return   # _on_player_spawned seats them
	player.sit_in(v, seat)
	if player.is_local() and _local_vehicle_id != v.entity_id:
		_local_vehicle_id = v.entity_id
		local_vehicle_changed.emit(v)


func _stand(key: String, v: Vehicle, at: Vector3) -> void:
	var player := world.players.get_player_by_key(key)
	if player == null or not player.is_inside_tree():
		return
	player.stand_up(at if at.is_finite() else v.net_pos + Vector3.UP * (v.tuning.clearance + v.tuning.hull_size.y))
	if player.is_local():
		_local_vehicle_id = 0
		local_vehicle_changed.emit(null)


func _on_player_spawned(player: Player) -> void:
	var v := vehicle_of(player.player_key)
	if v != null:
		_sit(player.player_key, v, v.seat_of(player.player_key))
	elif is_server():
		_free_trapped.call_deferred(player.player_key)


## Somebody who logged out where a vehicle stands now comes back beside it, not in its walls.
func _free_trapped(key: String) -> void:
	var player := world.players.get_player_by_key(key) if is_instance_valid(world) and world.players != null else null
	if player == null or not player.is_inside_tree():
		return
	for v: Vehicle in get_vehicles():
		var local := v.global_transform.affine_inverse() * player.global_position
		var half := v.tuning.hull_size * 0.5
		if absf(local.x) < half.x + 0.4 and absf(local.z) < half.z + 0.4 and local.y > -1.0 and local.y < v.tuning.clearance + v.tuning.hull_size.y \
				and not v.probe.can_stand(player.global_position):
			world.players.server_teleport(key, find_exit(v, 0))
			return


## Waking up in the bunk of a Mule that is on the move: straight into a seat.
func _on_player_respawned(player_key: String) -> void:
	if not is_server():
		return
	var v := get_vehicle(world.survival.get_respawn_cot(player_key))
	if v == null or v.get_driver() == "":
		return
	if v.free_seat() < 0 or server_seat(player_key, v.entity_id) != "":
		world.players.server_teleport(player_key, find_exit(v, 0))


func _on_player_died(player_key: String, _cause: Variant = null) -> void:
	server_unseat(player_key)


## Feet position for someone getting out: beside it, then further round, then on top, then the last clear
## spot it drove through. Never inside a wall.
func find_exit(v: Vehicle, seat: int) -> Vector3:
	var half := v.tuning.hull_size * 0.5
	var pose := v.global_transform
	var flat := Basis(Vector3.UP, atan2(pose.basis.z.x, pose.basis.z.z))
	var eye := v.seat_transform(seat).origin + Vector3.UP * v.tuning.eye_height
	for ring: float in config.exit_rings:
		for degrees: float in EXIT_ANGLES:
			var dir := Vector3(sin(deg_to_rad(degrees)), 0.0, -cos(deg_to_rad(degrees)))
			var edge := minf(half.x / maxf(absf(dir.x), 0.001), half.z / maxf(absf(dir.z), 0.001))
			var spot := pose.origin + flat * (dir * (edge + ring))
			var y := v.probe.ground_at(spot.x, spot.z, pose.origin.y + v.tuning.step_height + 0.6)
			spot.y = y + GROUND_LIFT
			if absf(y - pose.origin.y) > 2.2 or not v.probe.inside_map(spot, 1.0) or not v.probe.can_stand(spot):
				continue
			if v.probe.clear_line(eye, spot + Vector3.UP) and v.probe.clear_line(spot + Vector3.UP, eye):
				return spot
	var top := pose.origin + Vector3.UP * (v.tuning.clearance + v.tuning.hull_size.y + v.tuning.eye_height + 0.4)
	if v.probe.can_stand(top) and v.probe.clear_line(eye, top + Vector3.UP):
		return top
	var last: Vector3 = (_track.get(v.entity_id, {}) as Dictionary).get("clear", Vector3.INF)
	if last.is_finite() and last.distance_to(pose.origin) > half.length() and v.probe.can_stand(last):
		return last
	var spare := find_spot(v, pose.origin, 2.0)
	return spare.origin if spare.origin.is_finite() else world.environment.get_spawn_point()


## Where a seated player is written into the save (they never load inside a hull).
func safe_position(player: Player) -> Vector3:
	var v := vehicle_of(player.player_key)
	return find_exit(v, v.seat_of(player.player_key)) if v != null else player.global_position


# --- Motion ---------------------------------------------------------------------------------------

## Driver's client, every physics step.
func local_driven(v: Vehicle, delta: float) -> void:
	_send_wait -= delta
	if is_server():
		_charge_for(v, v.motor.take_distance())
		_hit(v, v.motor.take_impact())
		_nudge(v, v.motor.take_nudged())
		_remember_clear(v)
	if _send_wait > 0.0:
		return
	_send_wait = 1.0 / config.send_rate
	var m := v.motor
	if is_server():
		_relay(v, 1)
		return
	_srv_motion.rpc_id(1, v.entity_id, v.epoch, m.position, m.yaw, m.velocity, m.up, m.steer, m.boost)
	var hit := m.take_impact()
	if hit > v.tuning.safe_impact:
		_srv_impact.rpc_id(1, v.entity_id, hit)
	for id: int in m.take_nudged():
		_srv_nudge.rpc_id(1, v.entity_id, id)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _srv_motion(entity_id: int, epoch: int, pos: Vector3, yaw: float, velocity: Vector3, up: Vector3, steer: float, boosting: bool) -> void:
	if is_server():
		server_motion(sender_key(), entity_id, epoch, pos, yaw, velocity, up, steer, boosting)


## Server: check a driver's report. Good ones are applied and relayed, bad ones send the driver back.
## Returns whether it was accepted.
func server_motion(key: String, entity_id: int, epoch: int, pos: Vector3, yaw: float, velocity: Vector3, up: Vector3, steer: float, boosting: bool) -> bool:
	var v := get_vehicle(entity_id)
	if v == null or key == "" or v.get_driver() != key or epoch != v.epoch:
		return false
	var reason := _check_motion(v, pos, yaw, velocity, up, steer)
	if reason != "":
		server_jump(v, v.net_pos, v.net_yaw)
		return false
	var moved := Vector2(pos.x - v.net_pos.x, pos.z - v.net_pos.z).length()
	v.receive_state(pos, yaw, velocity, up, clampf(steer, -1.0, 1.0), boosting and v.tuning.boost_speed > 0.0)
	_charge_for(v, moved)
	_remember_clear(v)
	_relay(v, peer_for_key(key))
	return true


func _check_motion(v: Vehicle, pos: Vector3, yaw: float, velocity: Vector3, up: Vector3, steer: float) -> String:
	if not pos.is_finite() or not is_finite(yaw) or not velocity.is_finite() or not up.is_finite() or not is_finite(steer):
		return "invalid"
	if absf(yaw) > TAU or up.y < 0.2 or absf(up.length() - 1.0) > 0.1 or velocity.length() > VehicleMotor.SPEED_LIMIT + 1.0:
		return "invalid"
	if not v.probe.inside_map(pos, config.map_margin - 1.0):
		return "outside the map"
	if pos.y < v.probe.terrain_height(pos.x, pos.z) - config.sink_limit:
		return "under the ground"
	var t: Dictionary = _track[v.entity_id]
	var dt := maxf(0.0, _clock - float(t["time"]))
	var fastest := v.tuning.fastest() * config.speed_allowance
	var budget := minf(float(t["budget"]) + fastest * dt, fastest * config.burst_seconds)
	var rise := minf(float(t["rise"]) + config.rise_speed * dt, config.rise_speed * config.burst_seconds)
	var moved := Vector2(pos.x - v.net_pos.x, pos.z - v.net_pos.z).length()
	var climbed := maxf(0.0, pos.y - v.net_pos.y)
	t["time"] = _clock
	t["budget"] = budget
	t["rise"] = rise
	if moved > budget:
		return "too fast"
	if climbed > rise + v.tuning.step_height:
		return "too high"
	t["budget"] = budget - moved
	t["rise"] = maxf(0.0, rise - climbed)
	return ""


## Server -> everyone but the one who moves it.
func _relay(v: Vehicle, except_peer: int) -> void:
	for peer: int in multiplayer.get_peers():
		if peer != except_peer:
			_cl_motion.rpc_id(peer, v.entity_id, v.net_pos, v.net_yaw, v.net_velocity, v.net_up, v.net_steer, v.net_boost)


@rpc("authority", "call_remote", "unreliable_ordered")
func _cl_motion(entity_id: int, pos: Vector3, yaw: float, velocity: Vector3, up: Vector3, steer: float, boosting: bool) -> void:
	var v := get_vehicle(entity_id)
	if v != null and not v.owns_motion():
		v.receive_state(pos, yaw, velocity, up, steer, boosting)


## Server: an empty vehicle moved under the host's own simulation.
func server_rolled(v: Vehicle, delta: float) -> void:
	v.motor.take_distance()
	_hit(v, v.motor.take_impact())
	_nudge(v, v.motor.take_nudged())
	_update_parked(v)
	_send_wait -= delta
	if _send_wait <= 0.0:
		_send_wait = 1.0 / config.send_rate
		_relay(v, 1)


## Server: an empty vehicle came to rest. Everyone gets the exact pose, and it may link to power.
func server_settled(v: Vehicle) -> void:
	if world.building.is_protected_space(str(v.get_meta("piece_id", "")), v.global_transform):
		var spot := find_spot(v, v.motor.position, config.search_step)
		if spot.origin.is_finite():
			server_jump(v, spot.origin, v.motor.yaw)
			return
	_cl_rest.rpc(v.entity_id, v.motor.position, v.motor.yaw, v.motor.up)
	_update_parked(v)


@rpc("authority", "call_remote", "reliable")
func _cl_rest(entity_id: int, pos: Vector3, yaw: float, up: Vector3) -> void:
	var v := get_vehicle(entity_id)
	if v != null and not v.owns_motion():
		v.receive_state(pos, yaw, Vector3.ZERO, up, 0.0, false)


## Server: put a vehicle somewhere on every peer, driver included.
func server_jump(v: Vehicle, pos: Vector3, yaw: float) -> void:
	if not is_server():
		return
	var aboard: Dictionary = {}
	for p: Player in world.players.get_all_players():
		if not p.is_riding() and v.is_inside(p.global_position):
			aboard[p.player_key] = v.to_local(p.global_position)
	var t: Dictionary = _track[v.entity_id]
	t["budget"] = v.tuning.fastest() * config.burst_seconds
	t["rise"] = config.rise_speed
	t["time"] = _clock
	_cl_jump.rpc(v.entity_id, pos, yaw, v.epoch + 1)
	for key: String in aboard:   # whoever stood in the cabin comes along
		world.players.server_teleport(key, v.global_transform * (aboard[key] as Vector3) + Vector3.UP * GROUND_LIFT)
	_update_parked(v)


@rpc("authority", "call_local", "reliable")
func _cl_jump(entity_id: int, pos: Vector3, yaw: float, epoch: int) -> void:
	var v := get_vehicle(entity_id)
	if v != null:
		v.epoch = epoch
		v.jump_to(pos, yaw)


## Parked = left and still. Only then does it hang on the power network (rebuilt on the change alone).
func _update_parked(v: Vehicle) -> void:
	var still := v.is_left() and (not v.is_awake() or v.motor.is_settled())
	if v.parked == still:
		return
	v.parked = still
	world.power._recompute()
	if still and v.is_docked():
		v.dock = v.motor.position
		v.dock_yaw = v.motor.yaw


# --- Energy, hull, creatures (server) ----------------------------------------------------------------

func _charge_for(v: Vehicle, metres: float) -> void:
	if metres > 0.0:
		v.spend(metres * v.tuning.joules_per_metre * (v.tuning.boost_energy_mult if v.net_boost else 1.0))


func _hit(v: Vehicle, speed: float) -> void:
	if speed > v.tuning.safe_impact:
		v.hull = clampf(v.hull - (speed - v.tuning.safe_impact) * v.tuning.impact_damage, 0.0, 1.0)


@rpc("any_peer", "call_remote", "reliable")
func _srv_impact(entity_id: int, speed: float) -> void:
	var v := get_vehicle(entity_id)
	if is_server() and v != null and is_finite(speed) and v.get_driver() == sender_key() and v.get_driver() != "":
		_hit(v, clampf(speed, 0.0, v.tuning.fastest()))


@rpc("any_peer", "call_remote", "reliable")
func _srv_nudge(entity_id: int, creature_id: int) -> void:
	var v := get_vehicle(entity_id)
	if is_server() and v != null and v.get_driver() == sender_key() and v.get_driver() != "":
		_nudge(v, [creature_id])


## A small animal in the way takes a scratch, never more than one a second.
func _nudge(v: Vehicle, ids: Array[int]) -> void:
	for id: int in ids:
		var c := world.creatures.get_creature(id)
		var t: Dictionary = _track.get(v.entity_id, {})
		if c == null or t.is_empty() or c.def.max_health > v.tuning.nudge_health \
				or c.global_position.distance_to(v.global_position) > config.nudge_reach \
				or _clock - float(t.get("nudged", -INF)) < VehicleMotor.NUDGE_SECONDS:
			continue
		t["nudged"] = _clock
		world.creatures.server_damage(id, v.tuning.nudge_damage, "")


## CreatureService asks before a bite lands: what is left of it for the rider. The hull takes a dent and a
## shove; after a couple of knocks hunters lose interest in the machine for a while.
func absorb_bite(key: String, amount: float, from: Vector3) -> float:
	var v := vehicle_of(key)
	if not is_server() or v == null:
		return amount
	var t: Dictionary = _track[v.entity_id]
	if _clock - float(t["bite"]) < config.bite_interval_s or _clock < float(t["calm"]):
		return 0.0
	t["bite"] = _clock
	v.hull = maxf(0.0, v.hull - v.tuning.bite_hull_damage)
	var away := v.global_position - from
	away.y = 0.0
	if away.length_squared() > 0.01 and v.tuning.bite_shove > 0.0:
		_cl_shove.rpc(v.entity_id, away.normalized() * v.tuning.bite_shove)
	t["knocks"] = int(t["knocks"]) + 1
	if int(t["knocks"]) >= config.knocks_before_calm:
		t["knocks"] = 0
		t["calm"] = _clock + config.calm_s
	return amount * v.tuning.bite_share


@rpc("authority", "call_local", "reliable")
func _cl_shove(entity_id: int, velocity: Vector3) -> void:
	var v := get_vehicle(entity_id)
	if v == null:
		return
	if v.owns_motion():
		v.shove(velocity)
	if v.visual != null:
		v.visual.knock(velocity)


## Hunters leave this rider be: they have just learned that the machine does not taste of anything.
func is_left_alone(key: String) -> bool:
	var v := vehicle_of(key)
	return v != null and _clock < float((_track[v.entity_id] as Dictionary)["calm"])


## How much further than usual hunters notice this player (1 on foot or standing still).
func noise_of(key: String) -> float:
	var v := vehicle_of(key)
	if v == null:
		return 1.0
	var share := clampf((v.get_speed() - config.quiet_speed) / maxf(v.tuning.top_speed - config.quiet_speed, 0.1), 0.0, 1.0)
	return lerpf(1.0, v.tuning.noise_range_mult, share)


# --- Panel actions ----------------------------------------------------------------------------------

func request_action(entity_id: int, action: String) -> void:
	_srv_action.rpc_id(1, entity_id, action)


@rpc("any_peer", "call_local", "reliable")
func _srv_action(entity_id: int, action: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	var reason := server_action(key, entity_id, action)
	if reason != "" and key != "":
		world.building.server_notify(key, reason)


## Server: one panel action. Returns "" or what to tell the player.
func server_action(key: String, entity_id: int, action: String) -> String:
	var v := get_vehicle(entity_id)
	var player := world.players.get_player_by_key(key) if key != "" else null
	if v == null or player == null or world.survival.is_dead(key):
		return ""
	if action == ACTION_RECALL:
		return _recall(v)
	if player.global_position.distance_to(v.global_position) > config.panel_reach:
		return "Too far away"
	match action:
		ACTION_CELL:
			return _swap_cell(v, key)
		ACTION_REPAIR:
			return _repair(v, key)
		ACTION_FREE:
			return _free(v)
		ACTION_STEP:
			return _step_through(v, key, player)
		ACTION_LIGHT:
			if v.seat_of(key) == 0:
				v.headlight = not v.headlight and v.progress > 0.0
	return ""


## Through the hatch of a cabin, in or out. Works on any ground, ramp or no ramp.
func _step_through(v: Vehicle, key: String, player: Player) -> String:
	if not v.get_door_spot().is_finite() or player.is_riding():
		return ""
	if v.get_speed() > v.tuning.exit_speed:
		return "Wait until it stops"
	world.players.server_teleport(key, find_exit(v, 0) if v.is_inside(player.global_position) else v.get_door_spot())
	return ""


func _swap_cell(v: Vehicle, key: String) -> String:
	if not v.tuning.swaps_cells:
		return "This battery is built in. Park it by a base or in the sun"
	if v.progress >= CELL_FULL_ENOUGH:
		return "The battery is already full"
	if not world.inventory.server_take(InventoryService.player_inv_id(key), {FULL_CELL: 1}):
		return "Needs a charged power cell"
	world.inventory.server_give(key, EMPTY_CELL, 1)
	v.set_charge(1.0)
	return ""


func _repair(v: Vehicle, key: String) -> String:
	if v.hull >= 1.0:
		return "Nothing to repair"
	if not world.inventory.server_take(InventoryService.player_inv_id(key), v.tuning.repair_cost):
		return "Not enough materials"
	v.hull = 1.0
	return ""


func _free(v: Vehicle) -> String:
	var t: Dictionary = _track[v.entity_id]
	if _clock - float(t["freed"]) < config.free_cooldown_s:
		return "Give it a moment"
	if v.get_speed() > v.tuning.limp_speed:
		return "Stop first"
	var spot := find_spot(v, v.global_position, config.search_step)
	if not spot.origin.is_finite():
		return "No clear ground nearby. Recall it from the map"
	t["freed"] = _clock
	server_jump(v, spot.origin, v.net_yaw)
	return ""


func _recall(v: Vehicle) -> String:
	var t: Dictionary = _track[v.entity_id]
	if v.is_occupied() or v.has_standing():
		return "Somebody is in it"
	if _clock - float(t["recalled"]) < config.recall_cooldown_s:
		return "It is still on its way back"
	var spot := find_spot(v, v.dock, 0.0)
	if not spot.origin.is_finite():
		return "Its dock is blocked"
	t["recalled"] = _clock
	v.spend(v.get_capacity() * config.recall_cost)
	server_jump(v, spot.origin, v.dock_yaw)
	return ""


# --- Never lost --------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured():
		return
	_clock += delta
	if not is_server():
		return
	_watch_wait -= delta
	if _watch_wait > 0.0:
		return
	_watch_wait = config.watch_interval_s
	for v: Vehicle in get_vehicles():
		_watch(v)


## Server: anything under the ground, outside the map or invalid is set down where it can be used.
func _watch(v: Vehicle) -> void:
	var at := v.global_position
	var ok := at.is_finite() and v.probe.inside_map(at, config.map_margin - 2.0) \
			and at.y >= v.probe.terrain_height(at.x, at.z) - config.sink_limit
	if ok:
		if v.get_driver() != "" and _clock - float(_track[v.entity_id]["time"]) > config.silence_s and not v.is_driven_here():
			v.net_velocity = Vector3.ZERO
		return
	var from: Vector3 = _track[v.entity_id]["clear"]
	if at.is_finite():
		var limit := v.probe.half_map - config.map_margin - 1.0
		from = Vector3(clampf(at.x, -limit, limit), 0.0, clampf(at.z, -limit, limit))
	var spot := find_spot(v, from, 0.0)
	server_jump(v, spot.origin if spot.origin.is_finite() else v.dock, v.net_yaw if is_finite(v.net_yaw) else 0.0)


## Nearest clear, level place for this vehicle around `from`, at least `nearest` metres away. Its origin is
## infinite when there is none within the search radius.
func find_spot(v: Vehicle, from: Vector3, nearest: float) -> Transform3D:
	var radius := nearest
	while radius <= config.search_radius:
		var count := 1 if radius < 0.1 else SEARCH_ANGLES
		for i in count:
			var angle := TAU * i / count
			var x := from.x + sin(angle) * radius
			var z := from.z + cos(angle) * radius
			var xf := _spot_at(v, x, z, v.net_yaw if is_finite(v.net_yaw) else 0.0)
			if xf.origin.is_finite():
				return xf
		radius += config.search_step
	return Transform3D(Basis.IDENTITY, Vector3.INF)


func _spot_at(v: Vehicle, x: float, z: float, yaw: float) -> Transform3D:
	var none := Transform3D(Basis.IDENTITY, Vector3.INF)
	var y := v.probe.terrain_height(x, z)
	if not v.probe.inside_map(Vector3(x, y, z), config.map_margin + 1.0):
		return none
	var across := v.tuning.hull_size.length() * 0.5
	var normal := Vector3(v.probe.terrain_height(x - across, z) - v.probe.terrain_height(x + across, z), across * 2.0,
		v.probe.terrain_height(x, z - across) - v.probe.terrain_height(x, z + across)).normalized()
	if normal.angle_to(Vector3.UP) > deg_to_rad(config.level_degrees):
		return none
	var b := VehicleMotor.basis_for(yaw, normal)
	var hull := Transform3D(b, Vector3(x, y, z) + b.y * (v.tuning.clearance + v.tuning.hull_size.y * 0.5))
	if v.probe.hull_blocked(hull) or world.building.is_protected_space(str(v.get_meta("piece_id", "")), Transform3D(b, Vector3(x, y, z))):
		return none
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y, z))


## The last open ground it drove over, for exits when every side is blocked.
func _remember_clear(v: Vehicle) -> void:
	var t: Dictionary = _track.get(v.entity_id, {})
	if t.is_empty() or v.net_velocity.length() < 1.0 or absf(v.net_pos.y - v.probe.terrain_height(v.net_pos.x, v.net_pos.z)) > 0.5:
		return
	var last: Vector3 = t["clear"]
	if last.distance_to(v.net_pos) > v.tuning.hull_size.length() * 2.0:
		t["clear"] = t.get("next_clear", last)
		t["next_clear"] = v.net_pos + Vector3.UP * GROUND_LIFT


## Building near a sleeping vehicle may lift or free it.
func _on_pieces_changed(entity_id: int) -> void:
	if not is_server():
		return
	for v: Vehicle in get_vehicles():
		if v.entity_id != entity_id:
			v.wake()
