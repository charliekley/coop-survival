class_name SurvivalService
extends WorldService
## Per-player survival stats: health, oxygen, hunger, thirst. Server simulates and sends each
## player their own stats. Death drops a backpack container with the inventory; respawn at the pod, or
## beside the player's chosen sleeping cot.
## OWNER: agent A (player/survival).
##
## Surface suit filters recharge slowly outside danger. Pressurized air refills fast. Base O2 plus
## world.inventory.get_equipment_stat(key, "o2_capacity").
##
## Clients hold a mirror of their OWN stats only (`_stats[local_key]`, full snapshot incl. maxima).

signal stats_changed(player_key: String, stats: Dictionary)
signal player_died(player_key: String, cause: String)
signal player_respawned(player_key: String)
## Every peer: someone died (teammate toasts). `cause` is a death cause id ("suffocation", "creature", ...).
signal anyone_died(player_key: String, cause: String)
## Owning client + server: this player's respawn point is now a cot (entity id).
signal respawn_point_set(player_key: String, entity_id: int)

const CONFIG_PATH := "res://data/config/survival.tres"
## World difficulty ids (world.info["difficulty"]).
const DIFFICULTY_NORMAL := "normal"
const DIFFICULTY_RELAXED := "relaxed"
## Hazard ids in a stats snapshot's "hazards" (and death cause "heat").
const HAZARD_SPORES := "spores"
const HAZARD_HEAT := "heat"
const HAZARD_THIN_AIR := "thin_air"
## Stats snapshot key: the player's current heat resistance (0..1, see get_heat_resist).
const STAT_HEAT_RESIST := "heat_resist"
const PERCENT := 100.0

var config: SurvivalConfig
## Server-only: multiplies simulated time (tests / debugging).
var time_scale: float = 1.0

## player_key -> {health, oxygen, hunger, thirst, dead, cause} (server: authoritative; client: mirror
## of the local player holding the full snapshot).
var _stats: Dictionary = {}
var _dirty: Dictionary = {}
var _sync_timer: float = 0.0
## entity_id -> Vector3 (server)
## A dropped backpack settles on whatever is below it: from this far above the body to this far down.
const BACKPACK_PROBE_UP := 0.5
const BACKPACK_PROBE_DOWN := 30.0
const BACKPACK_FLOOR_MASK := 1 | 4

var _backpacks: Dictionary = {}
var _pending_backpacks: Array = []
var _backpack_container: Node3D
## Server: player_key -> entity id of the cot they respawn at (falls back to the pod if it's gone).
var _spawn_cots: Dictionary = {}
## Every peer: the local player's respawn cot (0 = the pod), for the compass and map.
var local_respawn_cot: int = 0


func _ready() -> void:
	config = load(CONFIG_PATH) as SurvivalConfig
	if config == null:
		config = SurvivalConfig.new()
	_backpack_container = world.make_entity_container("Backpacks", _spawn_backpack)


func get_save_key() -> String:
	return "survival"


func serialize() -> Dictionary:
	var stats: Dictionary = {}
	for k: String in _stats:
		var s: Dictionary = _stats[k]
		stats[k] = {"health": s["health"], "oxygen": s["oxygen"], "hunger": s["hunger"],
			"thirst": s["thirst"], "dead": s["dead"], "cause": s["cause"], "well_fed": float(s.get("well_fed", 0.0)),
			SurvivalModel.HEAT_GUARD: float(s.get(SurvivalModel.HEAT_GUARD, 0.0))}
	var packs: Array = []
	for id: int in _backpacks:
		packs.append({"id": id, "pos": Codec.v3(_backpacks[id])})
	return {"stats": stats, "backpacks": packs, "spawn_cots": _spawn_cots.duplicate()}


func deserialize(data: Dictionary) -> void:
	_stats.clear()
	_backpacks.clear()
	_pending_backpacks.clear()
	_spawn_cots.clear()
	var cots: Dictionary = data.get("spawn_cots", {})
	for k: String in cots:
		_spawn_cots[k] = int(cots[k])
	var stats: Dictionary = data.get("stats", {})
	for k: String in stats:
		var d: Dictionary = stats[k]
		_stats[k] = {
			"health": float(d.get("health", config.max_health)), "oxygen": float(d.get("oxygen", config.base_oxygen)),
			"hunger": float(d.get("hunger", config.max_hunger)), "thirst": float(d.get("thirst", config.max_thirst)),
			"dead": bool(d.get("dead", false)), "cause": str(d.get("cause", "")),
			"well_fed": float(d.get("well_fed", 0.0)),
			SurvivalModel.HEAT_GUARD: float(d.get(SurvivalModel.HEAT_GUARD, 0.0)),
		}
	for b: Variant in data.get("backpacks", []):
		var bd: Dictionary = b
		_backpacks[int(bd["id"])] = Codec.to_v3(bd.get("pos"))
		_pending_backpacks.append(int(bd["id"]))


func on_world_configured() -> void:
	world.register_air_provider(world.environment.is_in_wreck_air)
	world.register_shelter_provider(world.environment.is_in_pod_cabin)


func on_peer_ready(info: PlayerInfo) -> void:
	_spawn_pending_backpacks()
	if not _stats.has(info.player_key):
		_stats[info.player_key] = SurvivalModel.new_stats(config, get_max_oxygen(info.player_key))
	_send_stats(info.player_key)
	if _spawn_cots.has(info.player_key):
		_tell_respawn_point(info.player_key, int(_spawn_cots[info.player_key]), false)


# --- Queries --------------------------------------------------------------------------------------

func get_max_oxygen(player_key: String) -> float:
	var extra := 0.0
	if world != null and world.inventory != null:
		extra = world.inventory.get_equipment_stat(player_key, "o2_capacity")
	var count := _surveys(player_key)
	if count >= config.reserve_sites:
		extra += config.reserve_capacity
	if count >= config.deep_reserve_sites:
		extra += config.deep_reserve_capacity
	return config.base_oxygen + extra


func _surveys(key: String) -> int:
	return world.story.survey_count(key) if world != null and world.story != null else 0


## Descriptions shared by the PDA and the unlock toast.
func survey_rewards() -> Dictionary:
	return {
		config.reserve_sites: "Reserve valve   +%d O₂ capacity" % config.reserve_capacity,
		config.recycler_sites: "Recycler   −%d%% hunger and thirst drain" % roundi(config.recycler_saving * PERCENT),
		config.deep_reserve_sites: "Deep reserve   +%d O₂ capacity" % config.deep_reserve_capacity,
	}


## {"health", "max_health", "oxygen", "max_oxygen", "hunger", "thirst", "dead": bool, "cause"}
func get_stats(player_key: String) -> Dictionary:
	if not _stats.has(player_key):
		return {}
	if is_server():
		return _snapshot(player_key)
	return (_stats[player_key] as Dictionary).duplicate()


func get_local_stats() -> Dictionary:
	return get_stats(local_player_key())


func is_dead(player_key: String) -> bool:
	return bool((_stats.get(player_key, {}) as Dictionary).get("dead", false))


## Positions of death backpacks lying in the world (every peer; from the replicated nodes).
func get_backpack_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if _backpack_container != null:
		for n: Node in _backpack_container.get_children():
			if n is Backpack:
				out.append((n as Backpack).global_position)
	return out


func get_backpack_ids() -> Array[int]:
	var out: Array[int] = []
	for id: int in _backpacks:
		out.append(id)
	return out


func _snapshot(player_key: String) -> Dictionary:
	var s: Dictionary = (_stats[player_key] as Dictionary).duplicate()
	s["max_health"] = config.max_health
	s["max_oxygen"] = get_max_oxygen(player_key)
	s[STAT_HEAT_RESIST] = get_heat_resist(player_key)
	return s


## Server (and the owner's mirror via snapshots): fraction of vent heat damage this player shrugs off
## (0..1): suit layer gear (equipment stat `heat_resist`) and a thermal tonic, stacked multiplicatively.
func get_heat_resist(player_key: String) -> float:
	var gear := 0.0
	if world != null and world.inventory != null:
		gear = clampf(world.inventory.get_equipment_stat(player_key, config.heat_resist_stat), 0.0, 1.0)
	var s: Dictionary = _stats.get(player_key, {})
	var tonic := clampf(config.heat_guard_resist, 0.0, 1.0) if float(s.get(SurvivalModel.HEAT_GUARD, 0.0)) > 0.0 else 0.0
	return 1.0 - (1.0 - gear) * (1.0 - tonic)


## Fraction (0..1) of the barrens' extra oxygen drain this player's gear cancels.
func get_thin_air_resist(player_key: String) -> float:
	if world == null or world.inventory == null:
		return 0.0
	return clampf(world.inventory.get_equipment_stat(player_key, config.thin_air_resist_stat), 0.0, 1.0)


# --- Server simulation ----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not is_server() or not world.is_configured():
		return
	server_tick(delta * time_scale)
	_sync_timer += delta
	if _sync_timer >= config.sync_interval_s:
		_sync_timer = 0.0
		server_flush()


## Server: advance every online, living player by `delta` simulated seconds.
func server_tick(delta: float) -> void:
	if not is_server():
		return
	for key: String in _stats.keys():
		var s: Dictionary = _stats[key]
		var p := world.players.get_player_by_key(key)
		if p == null or bool(s["dead"]):
			continue
		var max_o2 := get_max_oxygen(key)
		var o2_mult := world.time_service.get_o2_drain_mult() if world.time_service != null else 1.0
		var relaxed := is_relaxed()
		o2_mult *= config.relaxed_o2_drain_mult if relaxed else 1.0
		var needs_mult := config.relaxed_needs_drain_mult if relaxed else 1.0
		if _surveys(key) >= config.recycler_sites:
			needs_mult *= 1.0 - config.recycler_saving
		var pos := p.global_position
		var breathable := world.is_breathable(pos)
		var hazards := get_hazards_at(pos, breathable)
		if hazards.has(HAZARD_THIN_AIR):
			o2_mult *= lerpf(config.thin_air_o2_drain_mult, 1.0, get_thin_air_resist(key))
		var storm := world.time_service != null and world.time_service.is_storm()
		var filtering := not breathable and not storm and hazards.is_empty()
		var ending := world.story.route if world.story != null else ""
		if ending in [StoryService.LIFT, StoryService.RETURN]:
			o2_mult *= config.rescue_bonus_rate
		if ending in [StoryService.GARDEN, StoryService.RETURN]:
			needs_mult *= config.garden_bonus_rate
		s["hazards"] = hazards
		s["filtering"] = filtering
		s["o2_rate"] = 0.0 if breathable or filtering else config.oxygen_drain_per_s * o2_mult
		var refill := 1.0 + maxf(0.0, world.inventory.get_equipment_stat(key, config.refill_stat)) if world.inventory != null else 1.0
		var died := SurvivalModel.step(s, delta, breathable, max_o2, config, o2_mult, needs_mult, filtering, refill)
		_dirty[key] = true
		if died:
			_kill(key, SurvivalModel.dominant_cause(s))
			continue
		if hazards.has(HAZARD_HEAT):
			if SurvivalModel.damage(s, config.vent_heat_damage_per_s * (1.0 - get_heat_resist(key)) * delta):
				_kill(key, HAZARD_HEAT)


## Everyone: hazard ids active at `pos` (vent heat; thin air outside breathable air in the barrens).
func get_hazards_at(pos: Vector3, breathable: bool) -> PackedStringArray:
	var out := PackedStringArray()
	var env := world.environment if world != null else null
	if env == null:
		return out
	if env.is_near_vent(pos, config.vent_heat_radius):
		out.append(HAZARD_HEAT)
	if not breathable:
		var cave := env.get_poi("cave")
		var r := env.config.cave_ring_radius + config.cave_margin
		if Vector2(pos.x - cave.x, pos.z - cave.z).length_squared() < r * r:
			out.append(HAZARD_SPORES)
		elif config.thin_air_biomes.has(env.get_biome_id(pos.x, pos.z)):
			out.append(HAZARD_THIN_AIR)
	return out


## Everyone: HUD lines for the hazards in a stats snapshot (the local player's on clients). Heat still
## shows while shielded, with how much of it the gear takes ("Extreme heat (60% shielded)").
func hazard_lines(stats: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for h: String in (stats.get("hazards", PackedStringArray()) as PackedStringArray):
		var label := str(config.hazard_labels.get(h, h))
		var resist := float(stats.get(STAT_HEAT_RESIST, 0.0)) if h == HAZARD_HEAT else 0.0
		var pct := roundi(resist * PERCENT)
		out.append(config.hazard_resist_format % [label, pct] if pct > 0 else label)
	return out


## Everyone: this world was created on Relaxed difficulty.
func is_relaxed() -> bool:
	return world != null and str(world.info.get("difficulty", DIFFICULTY_NORMAL)) == DIFFICULTY_RELAXED


## Everyone: how many seconds `oxygen` lasts outside in clear weather (the HUD's "60s").
func oxygen_seconds(oxygen: float) -> float:
	var rate := config.oxygen_drain_per_s * (config.relaxed_o2_drain_mult if is_relaxed() else 1.0)
	return oxygen / maxf(0.001, rate)


## Server: damage a creature deals to a player, after the world's difficulty and what `player_key` wears.
func creature_damage(amount: float, player_key: String = "") -> float:
	var guard := 0.0
	if player_key != "" and world != null and world.inventory != null:
		guard = clampf(world.inventory.get_equipment_stat(player_key, config.creature_guard_stat), 0.0, config.max_creature_guard)
	return amount * (config.relaxed_creature_damage_mult if is_relaxed() else 1.0) * (1.0 - guard)


## Server: send dirty snapshots now.
func server_flush() -> void:
	for key: String in _dirty.keys():
		_send_stats(key)
	_dirty.clear()


func server_damage(player_key: String, amount: float, cause: String = "") -> void:
	if not is_server() or not _stats.has(player_key):
		return
	var s: Dictionary = _stats[player_key]
	if SurvivalModel.damage(s, amount):
		_kill(player_key, cause)
	else:
		_send_stats(player_key)


## Apply consumable effects, e.g. {"hunger": 30, "thirst": 10, "health": 5, "oxygen": 50}.
func server_apply_effects(player_key: String, effects: Dictionary) -> void:
	if not is_server() or not _stats.has(player_key):
		return
	SurvivalModel.apply_effects(_stats[player_key], effects, get_max_oxygen(player_key), config)
	_send_stats(player_key)


func _send_stats(player_key: String) -> void:
	_dirty.erase(player_key)
	if not _stats.has(player_key):
		return
	var snap := _snapshot(player_key)
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_stats.rpc_id(peer, snap)
	stats_changed.emit(player_key, snap)


@rpc("authority", "call_remote", "reliable")
func _rpc_stats(snap: Dictionary) -> void:
	var key := local_player_key()
	var was_dead := is_dead(key)
	_stats[key] = snap
	var dead := bool(snap.get("dead", false))
	_apply_dead_lock(dead)
	stats_changed.emit(key, snap)
	if dead and not was_dead:
		player_died.emit(key, str(snap.get("cause", "")))
	elif was_dead and not dead:
		player_respawned.emit(key)


func _apply_dead_lock(dead: bool) -> void:
	var p := world.get_local_player() if world else null
	if p:
		p.input_locked = dead


func _kill(player_key: String, cause: String) -> void:
	var s: Dictionary = _stats[player_key]
	s["dead"] = true
	s["health"] = 0.0
	s["cause"] = cause
	var p := world.players.get_player_by_key(player_key)
	if p:
		_drop_backpack(player_key, p.global_position)
	if player_key == local_player_key():
		_apply_dead_lock(true)
	_send_stats(player_key)
	player_died.emit(player_key, cause)
	_rpc_anyone_died.rpc(player_key, cause)
	anyone_died.emit(player_key, cause)


@rpc("authority", "call_remote", "reliable")
func _rpc_anyone_died(player_key: String, cause: String) -> void:
	anyone_died.emit(player_key, cause)


# --- Respawn --------------------------------------------------------------------------------------

func request_respawn() -> void:
	_srv_respawn.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _srv_respawn() -> void:
	if not is_server():
		return
	server_respawn(sender_key())


func server_respawn(player_key: String) -> void:
	if not is_server() or not is_dead(player_key):
		return
	var s: Dictionary = _stats[player_key]
	s["dead"] = false
	s["cause"] = ""
	s["health"] = config.respawn_health
	s["oxygen"] = get_max_oxygen(player_key)
	s["hunger"] = maxf(float(s["hunger"]), config.respawn_min_hunger)
	s["thirst"] = maxf(float(s["thirst"]), config.respawn_min_thirst)
	world.players.server_teleport(player_key, get_respawn_position(player_key))
	if player_key == local_player_key():
		_apply_dead_lock(false)
	_send_stats(player_key)
	player_respawned.emit(player_key)


# --- Respawn point (sleeping cots) ---------------------------------------------------------------

## Client: make cot `entity_id` your respawn point (server checks it's a cot and you're next to it).
func request_set_respawn(entity_id: int) -> void:
	_srv_set_respawn.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_set_respawn(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var p: Player = world.players.get_player_by_key(key) if key != "" else null
	var cot := _cot_node(entity_id)
	if p == null or cot == null or is_dead(key):
		return
	if p.global_position.distance_to(cot.global_position) > world.time_service.config.sleep_range:
		return
	_spawn_cots[key] = entity_id
	_tell_respawn_point(key, entity_id, true)


## Server: let the owner know their respawn cot (`announce` = they just set it: toast).
func _tell_respawn_point(key: String, entity_id: int, announce: bool) -> void:
	var peer := peer_for_key(key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_respawn_point_set.rpc_id(peer, key, entity_id, announce)
	_on_respawn_point(key, entity_id, announce)


@rpc("authority", "call_remote", "reliable")
func _rpc_respawn_point_set(player_key: String, entity_id: int, announce: bool) -> void:
	_on_respawn_point(player_key, entity_id, announce)


func _on_respawn_point(key: String, entity_id: int, announce: bool) -> void:
	if key == local_player_key():
		local_respawn_cot = entity_id
	if announce:
		respawn_point_set.emit(key, entity_id)


## Every peer: where the local player's respawn cot stands (Vector3.INF if none or it's gone).
func get_local_respawn_cot_pos() -> Vector3:
	if local_respawn_cot <= 0 or world.building == null or world.time_service == null:
		return Vector3.INF
	if not world.time_service.config.is_cot(str(world.building.get_pieces().get(local_respawn_cot, ""))):
		return Vector3.INF
	return world.building.get_piece_transform(local_respawn_cot).origin


## Server: the cot entity id this player respawns at (0 = the pod).
func get_respawn_cot(player_key: String) -> int:
	var id := int(_spawn_cots.get(player_key, 0))
	return id if _cot_node(id) != null else 0


## Server: where this player comes back: beside their cot if it still stands, else at the pod.
func get_respawn_position(player_key: String) -> Vector3:
	var cot := _cot_node(int(_spawn_cots.get(player_key, 0)))
	if cot == null:
		return world.environment.get_spawn_point()
	if cot is Crawler:
		return (cot as Crawler).get_respawn_point()
	var side := cot.global_transform.basis.x.normalized() * config.cot_respawn_side
	return cot.global_position + side + Vector3.UP * config.cot_respawn_lift


func _cot_node(entity_id: int) -> Node3D:
	if entity_id <= 0 or world.building == null or world.time_service == null:
		return null
	if not world.time_service.config.is_cot(str(world.building.get_pieces().get(entity_id, ""))):
		return null
	return world.building.get_piece_node(entity_id)


# --- Backpacks ------------------------------------------------------------------------------------

func _spawn_backpack(data: Dictionary) -> Node:
	var bp := Backpack.new()
	bp.entity_id = int(data["id"])
	bp.name = "Backpack_%d" % bp.entity_id
	bp.position = Codec.to_v3(data["pos"])
	bp.ready.connect(func() -> void:
		bp.interactable.interacted.connect(func(_p: Player) -> void: request_recover(bp.entity_id)))
	return bp


func _spawn_pending_backpacks() -> void:
	for id: int in _pending_backpacks:
		if _backpacks.has(id):
			_spawn_backpack_node(id, _backpacks[id])
	_pending_backpacks.clear()


func _spawn_backpack_node(entity_id: int, pos: Vector3) -> void:
	var spawner: MultiplayerSpawner = _backpack_container.get_meta("spawner")
	spawner.spawn({"id": entity_id, "pos": Codec.v3(pos)})


## Server: move the player's whole inventory into a new backpack at `pos` (equipment is kept).
func _drop_backpack(player_key: String, pos: Vector3) -> void:
	var inv := world.inventory.get_player_inventory(player_key)
	if inv == null or inv.is_empty():
		return
	var id := world.new_entity_id()
	var bp_inv := world.inventory.server_create_inventory(
		InventoryService.container_inv_id(id), maxi(config.backpack_slots, inv.size()))
	for i in inv.size():
		var slot := inv.get_slot(i)
		if not slot.is_empty():
			bp_inv.add(str(slot["id"]), int(slot["count"]))
	inv.clear()
	world.inventory.server_changed(inv.inventory_id)
	world.inventory.server_changed(bp_inv.inventory_id)
	pos = _ground_under(pos)
	_backpacks[id] = pos
	_spawn_backpack_node(id, pos)


## The floor or ground below `pos`, so a pack never hangs in the air where its owner died mid-jump.
func _ground_under(pos: Vector3) -> Vector3:
	var top := pos + Vector3.UP * BACKPACK_PROBE_UP
	var query := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * BACKPACK_PROBE_DOWN, BACKPACK_FLOOR_MASK)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query) if world.is_inside_tree() else {}
	if not hit.is_empty():
		return hit["position"]
	return Vector3(pos.x, minf(pos.y, world.get_height(pos.x, pos.z)), pos.z)


## Client: pick up a backpack's contents (any player may).
func request_recover(entity_id: int) -> void:
	_srv_recover.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_recover(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or is_dead(key) or not _backpacks.has(entity_id):
		return
	var p := world.players.get_player_by_key(key)
	if p == null or p.global_position.distance_to(_backpacks[entity_id]) > config.recover_distance:
		return
	var inv_id := InventoryService.container_inv_id(entity_id)
	var bp_inv := world.inventory.get_inventory(inv_id)
	if bp_inv != null:
		for i in bp_inv.size():
			var slot := bp_inv.get_slot(i)
			if slot.is_empty():
				continue
			var left := world.inventory.server_give(key, str(slot["id"]), int(slot["count"]), false)
			bp_inv.set_slot(i, str(slot["id"]), left)
		world.inventory.server_changed(inv_id)
	if bp_inv == null or bp_inv.is_empty():
		_remove_backpack(entity_id)
	else:
		_pack_full.rpc_id(sender_peer())


@rpc("authority", "call_local", "reliable")
func _pack_full() -> void:
	world.request_ui("message", {"text":"Backpack full. Remaining items are still in the pack."})


func _remove_backpack(entity_id: int) -> void:
	_backpacks.erase(entity_id)
	world.inventory.server_remove_inventory(InventoryService.container_inv_id(entity_id))
	var node := _backpack_container.get_node_or_null("Backpack_%d" % entity_id)
	if node:
		node.queue_free()
