class_name GatherService
extends WorldService
## Harvestable resource nodes (plants, rocks, ore, crash debris) with respawn.
## OWNER: agent B (inventory/gathering).
##
## On world configure the SERVER generates node placements from the seed and the environment POIs
## (stable ids 1..N for a given seed, see NodePlacer) and sends them to each joining client in a
## compact snapshot. Both sides instance the visuals locally under one container (no spawner).
## Hits go client -> request_hit -> server validates distance, held item and tool rule, counts hits,
## gives drops with world.inventory.server_give(), marks the node depleted and broadcasts the state.

signal node_state_changed(node_id: int, alive: bool)
## Owning client + server: a node broke and gave items.
signal harvested(player_key: String, node_id: int, drops: Dictionary)

const CONFIG_PATH := "res://data/config/gathering.tres"
## ItemDef.stats of side-grade tools (see docs/ARCHITECTURE.md "Side-grades").
const STAT_YIELD := "gather_yield"
const STAT_MAX_HARDNESS := "max_hardness"
const STAT_NO_SEEDS := "no_seeds"

var config: GatherConfig
var container: Node3D

## Static mineral coordinates, rebuilt with the node layout. Life state stays live.
const MINERAL_CELL_M := 64.0
var _minerals: Dictionary = {}
var _defs: Array[ResourceNodeDef] = []
var _pos: PackedVector3Array = PackedVector3Array()
var _yaw: PackedFloat32Array = PackedFloat32Array()
var _scale: PackedFloat32Array = PackedFloat32Array()
var _alive: PackedByteArray = PackedByteArray()
var _visual_nodes: Array[ResourceNode] = []
var _visuals: NodeVisuals = NodeVisuals.new()
## Server: node_id -> accumulated hits.
var _hits: Dictionary = {}
## Server: node_id -> seconds until respawn (< 0 = never).
var _depleted: Dictionary = {}
## Server: player_key -> Time.get_ticks_msec() of the last accepted hit.
var _last_hit_msec: Dictionary = {}
## Server: player_key -> ticks (ms) at which their tool has recovered from the swings so far.
var _swing_ready_msec: Dictionary = {}
## Server: when false the respawn clock only advances through server_tick() (tests).
var auto_tick: bool = true
var _cover_dirty: bool = false


func _ready() -> void:
	config = load(CONFIG_PATH) as GatherConfig
	if config == null:
		config = GatherConfig.new()
		push_warning("GatherService: %s missing, using defaults (no spawn rules)" % CONFIG_PATH)
	_visuals.set_config(config)


func _physics_process(delta: float) -> void:
	if _cover_dirty:
		_refresh_covered()
	if auto_tick and is_server() and world.is_configured():
		server_tick(delta)


func get_save_key() -> String:
	return "gathering"


## Server: {"depleted": {node_id: seconds_until_respawn (-1 = never)}, "hits": {node_id: hits}}
func serialize() -> Dictionary:
	var dep: Dictionary = {}
	for id: int in _depleted:
		dep[str(id)] = float(_depleted[id])
	var hits: Dictionary = {}
	for id: int in _hits:
		if int(_hits[id]) > 0 and not _depleted.has(id):
			hits[str(id)] = int(_hits[id])
	return {"depleted": dep, "hits": hits}


func deserialize(data: Dictionary) -> void:
	_depleted.clear()
	_hits.clear()
	var dep: Dictionary = data.get("depleted", {})
	for k: Variant in dep:
		var id := int(k)
		if id >= 1 and id <= _defs.size():
			_depleted[id] = float(dep[k])
	var hits: Dictionary = data.get("hits", {})
	for k: Variant in hits:
		var id := int(k)
		if id >= 1 and id <= _defs.size():
			_hits[id] = int(hits[k])
	for id in range(1, _defs.size() + 1):
		_apply_alive(id, not _depleted.has(id), false)


# --- Setup ------------------------------------------------------------------------------------------

func on_world_configured() -> void:
	if world.building != null:
		world.building.piece_placed.connect(func(_id: int, _piece: String) -> void: _cover_dirty = true)
		world.building.piece_removed.connect(func(_id: int) -> void: _cover_dirty = true)
	if not is_server():
		return
	world.environment.report_loading(0.89)
	var placements := plan_nodes(world.environment, int(world.info.get("seed", 0)), config)
	var def_ids: Array[String] = []
	for p: Dictionary in placements:
		def_ids.append(str(p["def"]))
	world.environment.report_loading(0.94)
	_set_nodes(def_ids, placements)
	world.environment.report_loading(0.96)


## Where every node of a world goes (list order = node id - 1): the placement table, with landmarks, vents
## and solid rock kept clear. Pure: the same built environment and seed always give the same list.
static func plan_nodes(env: GameEnvironment, world_seed: int, cfg: GatherConfig) -> Array[Dictionary]:
	var pois: Dictionary = {}
	for n: String in env.get_poi_names():
		pois[n] = env.get_poi(n)
	var landmark_sites: Array[Vector3] = []
	var zones: Array[Vector3] = []
	for id: String in env.get_landmarks():
		var spec := env.get_landmark_spec(id)
		var at := env.get_poi(id)
		landmark_sites.append(at)
		zones.append(Vector3(at.x, at.z, spec.clear_radius * cfg.landmark_keepout))
	var groups := {"vent_fields": env.get_vent_fields(), "landmarks": landmark_sites}
	var placements := NodePlacer.generate(world_seed, pois, env.get_world_size(), env.get_height, cfg, env.get_biome_id, groups)
	# Nobody mines standing in a vent's mouth.
	for v: Vector3 in env.get_vent_sites():
		zones.append(Vector3(v.x, v.z, cfg.vent_keepout))
	# Nor inside the crash wreck's rooms.
	zones.append(WreckInterior.node_keepout(env))
	# Solid rock formations: nodes inside a boulder or an outcrop could not be reached.
	zones.append_array(env.get_rock_zones())
	NodePlacer.push_out_of(placements, zones, env.get_height)
	return placements


func _set_nodes(def_ids: Array[String], placements: Array[Dictionary]) -> void:
	_clear_nodes()
	for i in placements.size():
		var def := Content.get_resource_node(def_ids[i])
		if def == null:
			push_error("GatherService: unknown resource node '%s'" % def_ids[i])
			continue
		var p := placements[i]
		_defs.append(def)
		_pos.append(p["pos"])
		if def.tool_kind == "pickaxe" and def.id != "rock":
			var cell := _mineral_cell(p["pos"])
			if not _minerals.has(cell):
				_minerals[cell] = []
			_minerals[cell].append(_defs.size())
		_yaw.append(float(p["yaw"]))
		_scale.append(float(p["scale"]))
		_alive.append(1)
	_build_visuals()


func _clear_nodes() -> void:
	_minerals.clear()
	_defs.clear()
	_pos.clear()
	_yaw.clear()
	_scale.clear()
	_alive.clear()
	_visual_nodes.clear()
	_depleted.clear()
	_hits.clear()
	if container:
		container.get_parent().remove_child(container)
		container.queue_free()
		container = null


## Shared material of node model `id` (follows the night glow and heartbeat); growbed crops borrow it.
func model_material(id: String) -> ShaderMaterial:
	var known := _visuals.get_model_materials().size()
	var m := _visuals._model_material(id)
	if world.environment != null and _visuals.get_model_materials().size() > known:
		world.environment.follow_heartbeat(m, world.environment.heartbeat_config.node_gain)
	return m


func _build_visuals() -> void:
	var env := world.environment
	if env != null and not env.night_glow_changed.is_connected(_visuals.set_night_glow):
		env.night_glow_changed.connect(_visuals.set_night_glow)
		_visuals.set_night_glow(env.get_night_glow())
	container = Node3D.new()
	container.name = "ResourceNodes"
	world.entities.add_child(container)
	var rng := RandomNumberGenerator.new()
	var world_seed := int(world.info.get("seed", 0))
	for i in _defs.size():
		var id := i + 1
		rng.seed = hash([world_seed, id])
		var n := ResourceNode.new()
		n.setup(id, _defs[i], _pos[i], _yaw[i], _scale[i], _visuals, rng, config, _on_node_used)
		container.add_child(n)
		_visual_nodes.append(n)
		if _alive[i] == 0:
			n.set_alive(false)
	_cover_dirty = world.building != null
	if env != null:
		for m: ShaderMaterial in _visuals.get_model_materials():
			env.follow_heartbeat(m, env.heartbeat_config.node_gain)
		if not env.graphics_applied.is_connected(_apply_draw_distance):
			env.graphics_applied.connect(_apply_draw_distance)
		if env.graphics != null:
			_apply_draw_distance(env.graphics)


## Hides the plants under built floors, so they don't grow up through them, and brings them back when the
## floor goes. Look and aim only: the node itself is untouched, so nothing needs replicating.
func _refresh_covered() -> void:
	_cover_dirty = false
	for i in _visual_nodes.size():
		if _defs[i].tool_kind != "pickaxe":
			_visual_nodes[i].set_covered(world.building.is_floored(_pos[i]))


## Scales node draw distances (and shadows) with the graphics preset (client look only).
func _apply_draw_distance(data: GraphicsPresetData) -> void:
	for n: ResourceNode in _visual_nodes:
		if is_instance_valid(n) and n.def != null:
			n.set_draw_distance(float(config.draw_distance.get(n.def.placement, config.draw_distance_default)) * data.flora_visibility,
				config.far_model_distance * data.flora_visibility)
			n.set_shadows(data.node_shadows)


func _on_node_used(node_id: int, item_id: String) -> void:
	request_hit(node_id, item_id)


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id == multiplayer.get_unique_id():
		return
	var idx := PackedInt32Array()
	var table: Array[String] = []
	for d: ResourceNodeDef in _defs:
		var t := table.find(d.id)
		if t < 0:
			table.append(d.id)
			t = table.size() - 1
		idx.append(t)
	var dead := PackedInt32Array()
	for id: int in _depleted:
		dead.append(id)
	_rpc_snapshot.rpc_id(info.peer_id, {
		"table": PackedStringArray(table), "idx": idx, "pos": _pos, "yaw": _yaw, "scale": _scale, "dead": dead,
	})


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(data: Dictionary) -> void:
	var table: PackedStringArray = data["table"]
	var idx: PackedInt32Array = data["idx"]
	var pos: PackedVector3Array = data["pos"]
	var yaw: PackedFloat32Array = data["yaw"]
	var scl: PackedFloat32Array = data["scale"]
	var def_ids: Array[String] = []
	var placements: Array[Dictionary] = []
	for i in idx.size():
		def_ids.append(table[idx[i]])
		placements.append({"pos": pos[i], "yaw": yaw[i], "scale": scl[i]})
	world.environment.report_loading(0.94)
	_set_nodes(def_ids, placements)
	world.environment.report_loading(0.96)
	for id: int in (data["dead"] as PackedInt32Array):
		_apply_alive(id, false, false)


# --- Queries (server and clients) --------------------------------------------------------------------

func is_node_alive(node_id: int) -> bool:
	return node_id >= 1 and node_id <= _alive.size() and _alive[node_id - 1] == 1


func get_node_def(node_id: int) -> ResourceNodeDef:
	return _defs[node_id - 1] if node_id >= 1 and node_id <= _defs.size() else null


static func _mineral_cell(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / MINERAL_CELL_M), floori(pos.z / MINERAL_CELL_M))


func minerals_near(center: Vector3, radius: float) -> Array[int]:
	var ids: Array[int] = []
	var low := _mineral_cell(center - Vector3.ONE * radius)
	var high := _mineral_cell(center + Vector3.ONE * radius)
	for x in range(low.x, high.x + 1):
		for z in range(low.y, high.y + 1):
			for id: int in _minerals.get(Vector2i(x, z), []):
				if is_node_alive(id) and center.distance_squared_to(_pos[id - 1]) <= radius * radius:
					ids.append(id)
	return ids


## Ids of all nodes (alive or not).
func get_node_ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in _defs.size():
		out.append(i + 1)
	return out


func get_node_position(node_id: int) -> Vector3:
	return _pos[node_id - 1] if node_id >= 1 and node_id <= _pos.size() else Vector3.ZERO


## The visual/collision node for an id (null if unknown).
func get_node_visual(node_id: int) -> ResourceNode:
	return _visual_nodes[node_id - 1] if node_id >= 1 and node_id <= _visual_nodes.size() else null


## Server: seconds until a depleted node respawns (-1 = never, 0 = alive).
func get_respawn_left(node_id: int) -> float:
	return float(_depleted.get(node_id, 0.0))


# --- Hitting --------------------------------------------------------------------------------------------

## Client: hit a node with the held item ("" = bare hands).
func request_hit(node_id: int, item_id: String) -> void:
	_srv_hit.rpc_id(1, node_id, item_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_hit(node_id: int, item_id: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "":
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_hit_msec.get(key, -1000000)) < int(config.min_hit_interval_s * 1000.0):
		return
	if check_hit(key, node_id, item_id) != "":
		return
	if not _swing_ready(key, item_id, now):
		return
	_last_hit_msec[key] = now
	server_hit(key, node_id, item_id)


## Server: a slow tool stays slow. Swings may arrive bunched up by the network, so a player can be up to
## `swing_burst_s` ahead of the tool's own pace, never further.
func _swing_ready(key: String, item_id: String, now: int) -> bool:
	var held := Content.get_item(item_id) if item_id != "" else null
	if held == null or config.min_hit_interval_s <= 0.0:
		return true
	var ready := maxi(now, int(_swing_ready_msec.get(key, 0)))
	if ready - now > int(config.swing_burst_s * 1000.0):
		return false
	_swing_ready_msec[key] = ready + int(held.use_interval * config.swing_pace_tolerance * 1000.0)
	return true


func on_peer_left(info: PlayerInfo) -> void:
	_last_hit_msec.erase(info.player_key)
	_swing_ready_msec.erase(info.player_key)


## Everyone: a light tool (`max_hardness`) cannot break seams that take more hits than that.
static func is_too_hard(held: ItemDef, def: ResourceNodeDef) -> bool:
	var limit := int(held.get_stat(STAT_MAX_HARDNESS)) if held != null else 0
	return limit > 0 and def != null and def.tool_kind == held.tool_kind and def.hits_to_break > limit


## Everyone: units a side-grade adds to each ordinary drop of the nodes it is made for.
func extra_yield(held: ItemDef, def: ResourceNodeDef) -> int:
	if held == null or def == null:
		return 0
	var suited := held.tool_kind == def.tool_kind if def.tool_kind != "" else \
			def.placement == config.flora_placement and held.tool_kind == config.knife_tool_kind
	return maxi(0, int(held.get_stat(STAT_YIELD))) if suited else 0


## Server: validate a hit; "" = OK, otherwise the reason.
func check_hit(key: String, node_id: int, item_id: String) -> String:
	var def := get_node_def(node_id)
	if def == null:
		return "unknown node"
	if not is_node_alive(node_id):
		return "depleted"
	var player := world.players.get_player_by_key(key)
	if player == null:
		return "no player"
	if player.global_position.distance_to(get_node_position(node_id)) > config.max_hit_distance:
		return "too far"
	var held: ItemDef = null
	if item_id != "":
		held = Content.get_item(item_id)
		var inv := world.inventory.get_player_inventory(key)
		if held == null or inv == null or inv.count_of(item_id) <= 0:
			return "item not owned"
	if def.tool_kind != "":
		if held == null or held.tool_kind != def.tool_kind or held.tool_tier < def.required_tier:
			return "wrong tool"
	if is_too_hard(held, def):
		return "too hard"
	return ""


## Server: apply a validated hit (no checks). Returns true if the node broke.
func server_hit(key: String, node_id: int, item_id: String) -> bool:
	var def := get_node_def(node_id)
	var power := 1
	var held: ItemDef = Content.get_item(item_id) if item_id != "" else null
	if held != null:
		if def.placement == config.flora_placement:
			if held.tool_kind == config.knife_tool_kind:
				power = config.knife_flora_multiplier
		elif def.tool_kind != "" and held.tool_kind == def.tool_kind:
			power = maxi(1, int(held.stats.get(config.gather_power_stat, 1)))
			if held.id == "mining_drill":
				power += int(world.inventory.get_equipment_stat(key,"drill_boost"))
	var hits := int(_hits.get(node_id, 0)) + power
	_hits[node_id] = hits
	_rpc_hit_fx.rpc(node_id)
	_hit_fx(node_id)
	if hits < def.hits_to_break:
		return false
	_hits.erase(node_id)
	_depleted[node_id] = def.respawn_time if def.respawn_time > 0.0 else -1.0
	_apply_alive(node_id, false, true)
	var extra := extra_yield(held, def)
	var all_drops: Dictionary = def.drops.duplicate()
	for item: String in def.drops:
		all_drops[item] = int(def.drops[item]) + extra
		world.inventory.server_give(key, item, int(all_drops[item]))
	var seedless := held != null and def.placement == config.flora_placement and held.get_stat(STAT_NO_SEEDS) > 0.0
	for bonus: String in def.bonus_drops:
		if seedless:
			break
		if randf() < float(def.bonus_drops[bonus]):
			world.inventory.server_give(key, bonus, 1)
			all_drops[bonus] = int(all_drops.get(bonus, 0)) + 1
	harvested.emit(key, node_id, all_drops)
	var peer := peer_for_key(key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_harvested.rpc_id(peer, key, node_id, all_drops)
	return true


## Server: advance respawn timers (called every physics frame; tests call it directly).
func server_tick(delta: float) -> void:
	if _depleted.is_empty():
		return
	for id: int in _depleted.keys():
		var left := float(_depleted[id])
		if left < 0.0:
			continue
		left -= delta
		if left <= 0.0:
			_depleted.erase(id)
			_hits.erase(id)
			_apply_alive(id, true, true)
		else:
			_depleted[id] = left


func _apply_alive(node_id: int, alive: bool, broadcast: bool) -> void:
	if node_id < 1 or node_id > _alive.size():
		return
	_alive[node_id - 1] = 1 if alive else 0
	if node_id <= _visual_nodes.size():
		_visual_nodes[node_id - 1].set_alive(alive)
	node_state_changed.emit(node_id, alive)
	if broadcast and is_server():
		_rpc_node_state.rpc(node_id, alive)


@rpc("authority", "call_remote", "reliable")
func _rpc_node_state(node_id: int, alive: bool) -> void:
	_apply_alive(node_id, alive, false)


@rpc("authority", "call_remote", "unreliable")
func _rpc_hit_fx(node_id: int) -> void:
	_hit_fx(node_id)


func _hit_fx(node_id: int) -> void:
	var n := get_node_visual(node_id)
	if n:
		n.punch()
	if world != null and world.get_audio() != null:
		world.get_audio().play_gather_hit(node_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_harvested(key: String, node_id: int, drops: Dictionary) -> void:
	harvested.emit(key, node_id, drops)
