class_name BuildService
extends WorldService
## Snap-grid base building: placement validation, spawning pieces (structures AND machines),
## deconstruction with refund, and the base's air/shelter zones.
## OWNER: agent D (building).
##
## ENTITY CONTRACT for piece scenes (BuildPieceDef.scene_path), used by machines (agent E):
##   root node gets meta "entity_id" (int) and "piece_id" (String) before it enters the tree.
##   optional methods on the root:
##     on_placed(world: World, entity_id: int) -> void       # every peer, after it entered the tree and is ready
##     serialize_entity() -> Dictionary                      # server, on save
##     deserialize_entity(data: Dictionary) -> void          # server, on load (after on_placed)
##     on_removed() -> void                                  # server, before freeing (clean up inventories)
##     apply_replicated_state(data: Dictionary) -> void      # every peer: spawn-data / broadcast state (doors)
## Pieces are replicated with a MultiplayerSpawner (world.make_entity_container) so late joiners
## get them automatically. The registry (entity_id -> piece/xform/owner) exists on every peer.

signal piece_placed(entity_id: int, piece_id: String)
signal piece_removed(entity_id: int)
## Local only: the server refused our placement (reason is human readable).
signal placement_rejected(reason: String)
## Local only: placement mode started / ended.
signal placement_changed(active: bool, piece_id: String)
## Local only: ghost validity changed (for UI hints).
signal placement_validity_changed(valid: bool, reason: String)

const CONTAINER_NAME: String = "Pieces"
## All four quarters of a cell (see _quarter_of).
const ALL_QUARTERS := 15

var config: BuildConfig
## Optional override `func(x: float, z: float) -> float` (unit tests); default is world.get_height.
var height_provider: Callable

var _container: Node3D
## entity_id -> {"piece": String, "xform": Transform3D, "owner": String}
var _pieces: Dictionary = {}
## Ids by type for compass markers, station storage and objective checks.
var _by_piece: Dictionary = {}
## slot key -> entity_id (grid pieces only)
var _slots: Dictionary = {}
## Vector2i cell -> Array of entity ids of shelter-relevant pieces
var _cells: Dictionary = {}
var _foundation_cells: Dictionary = {}
## Oxygen tethers (see TetherNetwork). Rebuilt lazily on every peer when pieces change.
var tethers: TetherNetwork = TetherNetwork.new()
var _tethers_dirty: bool = false
var _tether_lines: MeshInstance3D
# Spawner keeps the original transform. Late joiners also need the latest move.
var _moves: Dictionary = {}
const FINISH_RADIUS := 24.0
var _finishes: Dictionary = {}
var _coat_materials: Dictionary = {}
var _pending_states: Dictionary = {}
var _bounds_cache: Dictionary = {}
## piece id -> exact overlap Shape3D for footprints that are not boxes (null = use the box).
var _query_shapes: Dictionary = {}
var _query_shape: BoxShape3D = BoxShape3D.new()
var _placer: BuildPlacer
var _undo: Dictionary = {}  # player key -> last paid piece and expiry in simulation time
var _undo_clock := 0.0
const SENSOR_STEP := 0.15
const SENSOR_HOLD := 1.05
var _sensor_clock := 0.0
var _cycling: Dictionary = {}
var _sealing: Dictionary = {}
## Server: the escape pod's fixtures (config.pod_fixtures) have been placed in this world (saved).
var _pod_fitted: bool = false


func _init() -> void:
	config = BuildConfig.load_default()
	tethers.configure(config)


func _ready() -> void:
	if world == null:
		return  # standalone (unit tests)
	_container = world.make_entity_container(CONTAINER_NAME, _spawn_piece)


func on_world_configured() -> void:
	world.register_shelter_provider(is_enclosed)
	world.register_air_provider(is_enclosed)
	world.register_air_provider(is_tethered)
	world.register_light_provider(is_lamp_lit)
	_tethers_dirty = true
	var inv: Node = world.inventory
	if inv != null and inv.has_method("register_container_locator"):
		var locate := func(inventory_id: String) -> Vector3:
			var p: Variant = get_container_position(inventory_id)
			return p if p is Vector3 else Vector3.INF
		inv.call("register_container_locator", "container:", locate)
		inv.call("register_container_locator", "machine:", locate)


func get_save_key() -> String:
	return "building"


## Server: {"pieces": [{"id": int, "piece": String, "xform": Array(12), "owner": String, "state": {}}]}
func serialize() -> Dictionary:
	var list: Array = []
	var ids: Array = _pieces.keys()
	ids.sort()
	for id: int in ids:
		var e: Dictionary = _pieces[id]
		var node := get_piece_node(id)
		var state: Dictionary = {}
		if node != null and node.has_method("serialize_entity"):
			state = node.call("serialize_entity")
		if _finishes.has(id):
			state["coat"] = _finishes[id]
		list.append({"id": id, "piece": e["piece"], "xform": Codec.xform(e["xform"]), "owner": e["owner"], "state": state})
	return {"pieces": list, "pod_fitted": _pod_fitted}


func deserialize(data: Dictionary) -> void:
	# Worlds saved before the pod had fixtures get them on load.
	_pod_fitted = bool(data.get("pod_fitted", false))
	for raw: Variant in data.get("pieces", []):
		var d: Dictionary = raw
		var piece_id := str(d.get("piece", ""))
		if not Content.has_build_piece(piece_id):
			push_warning("BuildService: skipping unknown piece '%s' in save" % piece_id)
			continue
		_place_with_id(int(d.get("id", 0)), piece_id, Codec.to_xform(d.get("xform")),
			str(d.get("owner", "")), d.get("state", {}))


func on_peer_ready(info: PlayerInfo) -> void:
	# The first peer (the host's own player) arrives after the save was applied: fit the pod once.
	if not _pod_fitted:
		server_fit_pod()
	if info.peer_id == multiplayer.get_unique_id():
		return
	if not _finishes.is_empty():
		_cl_finish.rpc_id(info.peer_id, _finishes)
	if not _moves.is_empty():
		_cl_moves.rpc_id(info.peer_id, _moves)
	var states: Dictionary = {}
	for id: int in _pieces:
		var node := get_piece_node(id)
		if node != null and node.has_method("apply_replicated_state") and node.has_method("serialize_entity"):
			states[id] = node.call("serialize_entity")
	if not states.is_empty():
		_cl_state_snapshot.rpc_id(info.peer_id, states)


# --- Queries ---------------------------------------------------------------------------------------

func get_piece_node(entity_id: int) -> Node3D:
	return _container.get_node_or_null("P%d" % entity_id) as Node3D if _container != null else null


## World positions of every placed piece of one kind: [{"id", "pos", "owner"}] (every peer).
func get_pieces_of(piece_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _by_piece.has(piece_id):
		return out
	for id: int in _by_piece[piece_id]:
		var e: Dictionary = _pieces[id]
		out.append({"id": id, "pos": (e["xform"] as Transform3D).origin, "owner": str(e["owner"])})
	return out


## Objectives accept equivalent structural variants without changing exact item queries.
func objective_count(piece: String) -> int:
	var total := get_pieces_of(piece).size()
	if piece == "door_wall":
		total += get_pieces_of("airlock").size() + get_pieces_of("sensor_door").size() + get_pieces_of("angled_door_wall").size()
	elif piece == "roof":
		total += get_pieces_of("skylight").size() + get_pieces_of("tri_roof").size()
	elif piece == "foundation":
		total += get_pieces_of("tri_foundation").size()
	elif piece == "floor":
		total += get_pieces_of("tri_floor").size()
	elif piece == "wall":
		total += get_pieces_of("panorama").size() + get_pieces_of("window_wall").size() \
			+ get_pieces_of("angled_wall").size() + get_pieces_of("angled_window_wall").size()
	return total


## entity_id -> piece_id for all placed pieces.
func get_pieces() -> Dictionary:
	var out: Dictionary = {}
	for id: int in _pieces:
		out[id] = _pieces[id]["piece"]
	return out


func get_piece_owner(entity_id: int) -> String:
	return str((_pieces.get(entity_id, {}) as Dictionary).get("owner", ""))


func get_piece_transform(entity_id: int) -> Transform3D:
	return (_pieces.get(entity_id, {}) as Dictionary).get("xform", Transform3D.IDENTITY)


## Every peer: a vehicle moved itself. Keeps the registry (reach checks, saves, map, late joiners) on it.
func track_piece(entity_id: int, xform: Transform3D) -> void:
	if not _pieces.has(entity_id):
		return
	_pieces[entity_id].xform = xform
	if is_server():
		_moves[entity_id] = xform


## Whether a piece at `xform` would block the pod hatch, the wreck passage, a recorder or a scan site.
func is_protected_space(piece_id: String, xform: Transform3D) -> bool:
	return _protected_space(piece_id, xform) != ""


## Used by InventoryService (if it registers a locator): world position of a container/machine inventory.
## Returns a Vector3, or null when the inventory does not belong to a piece.
func get_container_position(inventory_id: String) -> Variant:
	var parts := inventory_id.split(":")
	if parts.size() < 2 or (parts[0] != "container" and parts[0] != "machine"):
		return null
	var id := int(parts[1])
	return (_pieces[id]["xform"] as Transform3D).origin if _pieces.has(id) else null


# --- Oxygen tethers ---------------------------------------------------------------------------------

## Air provider: inside the bubble of a tether that links back to the pod or a base.
func is_tethered(pos: Vector3) -> bool:
	_refresh_tethers()
	return tethers.is_in_air(pos)


func is_tether_active(entity_id: int) -> bool:
	_refresh_tethers()
	return tethers.is_active(entity_id)


## Light provider: within `lamp_radius` of a glow lamp (every peer, from the replicated registry).
func is_lamp_lit(pos: Vector3) -> bool:
	for id: int in _pieces:
		var e: Dictionary = _pieces[id]
		if e["piece"] == config.lamp_piece_id and (e["xform"] as Transform3D).origin.distance_to(pos) <= config.lamp_radius:
			return true
	return false


func _process(_delta: float) -> void:
	if _tethers_dirty:
		_refresh_tethers()


func _refresh_tethers() -> void:
	if not _tethers_dirty:
		return
	_tethers_dirty = false
	tethers.tethers.clear()
	tethers.anchors.clear()
	for id: int in _pieces:
		var e: Dictionary = _pieces[id]
		var origin := (e["xform"] as Transform3D).origin
		if e["piece"] == config.tether_piece_id:
			tethers.tethers[id] = origin
		elif config.tether_anchor_pieces.has(e["piece"]):
			tethers.anchors.append(origin)
	var env: Node = world.environment if world != null else null
	tethers.pod_position = env.call("get_poi", "pod") if env != null and env.has_method("get_poi") else Vector3.INF
	tethers.recompute()
	for id: int in tethers.tethers:
		var n := get_piece_node(id)
		if n != null and n.has_method("set_active"):
			n.call("set_active", tethers.is_active(id))
	_draw_tether_lines()


## Glowing lines from each linked tether's tip to what it links to (visual only, every peer).
func _draw_tether_lines() -> void:
	if DisplayServer.get_name() == "headless" or _container == null:
		return
	if _tether_lines == null:
		_tether_lines = MeshInstance3D.new()
		_tether_lines.name = "TetherLines"
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = config.tether_link_color
		mat.emission_enabled = true
		mat.emission = config.tether_link_color
		_tether_lines.material_override = mat
		_tether_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_tether_lines)
	var mesh := ImmediateMesh.new()
	if not tethers.links.is_empty():
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		var tip := Vector3.UP * config.tether_height
		for id: int in tethers.links:
			var a: Vector3 = tethers.tethers[id] + tip
			var target: Vector3 = tethers.links[id]
			var b := target + tip
			_add_sagging_line(mesh, a, b)
		mesh.surface_end()
	_tether_lines.mesh = mesh


func _add_sagging_line(mesh: ImmediateMesh, a: Vector3, b: Vector3) -> void:
	var segments := config.tether_line_segments
	var prev := a
	for i in range(1, segments + 1):
		var t := float(i) / float(segments)
		var p := a.lerp(b, t)
		p.y -= sin(t * PI) * config.tether_line_sag
		mesh.surface_add_vertex(prev)
		mesh.surface_add_vertex(p)
		prev = p


## True where a foundation/floor lies below (<= 3.5 m) and a roof/floor above (<= 4.5 m). A triangular
## tile only counts over its own half of the cell. Pure registry lookup: works headless without physics.
func is_enclosed(pos: Vector3) -> bool:
	var ids: Array = _cells.get(_cell_of(pos), [])
	var bit := 1 << _quarter_of(pos)
	var below := false
	var above := false
	for id: int in ids:
		var e: Dictionary = _pieces[id]
		if int(e["quarters"]) & bit == 0:
			continue
		var piece_id: String = e["piece"]
		var dy := pos.y - (e["xform"] as Transform3D).origin.y
		if config.shelter_floor_pieces.has(piece_id) and dy >= -config.shelter_level_tolerance and dy <= config.shelter_below_range:
			below = true
		if config.shelter_roof_pieces.has(piece_id) and dy < 0.0 and -dy <= config.shelter_above_range:
			above = true
		if below and above:
			return true
	return false


## True where a floor has been built over the ground at `pos` (every peer, from the replicated registry).
func is_floored(pos: Vector3) -> bool:
	var bit := 1 << _quarter_of(pos)
	for id: int in _cells.get(_cell_of(pos), []):
		var e: Dictionary = _pieces[id]
		var dy := pos.y - (e["xform"] as Transform3D).origin.y
		if int(e["quarters"]) & bit != 0 and config.shelter_floor_pieces.has(e["piece"]) \
				and dy >= config.floor_cover_range.x and dy <= config.floor_cover_range.y:
			return true
	return false


# --- Snapping --------------------------------------------------------------------------------------

## Snap a free transform to the build grid for a piece (shared by preview + server validation).
func snap_transform(piece_id: String, xform: Transform3D) -> Transform3D:
	var def := Content.get_build_piece(piece_id)
	if def == null:
		return xform
	match def.snap:
		BuildPieceDef.Snap.GRID_FLOOR:
			return _snap_grid_floor(piece_id, xform)
		BuildPieceDef.Snap.GRID_WALL:
			if config.diagonal_pieces.has(piece_id):
				return _snap_diagonal(xform)
			if config.partition_pieces.has(piece_id):
				return _snap_partition(xform)
			return _snap_grid_wall(xform)
		BuildPieceDef.Snap.FREE:
			var yaw := _snap_yaw(_yaw_of(xform), deg_to_rad(config.free_rotate_step_deg))
			return Transform3D(Basis(Vector3.UP, yaw), xform.origin)
	return xform


func _snap_grid_floor(piece_id: String, xform: Transform3D) -> Transform3D:
	var g := config.grid_size
	var cx := roundf(xform.origin.x / g) * g
	var cz := roundf(xform.origin.z / g) * g
	var base := _base_height(cx, cz)
	var y := base
	if not config.foundation_pieces.has(piece_id):
		y = base + float(_level_of(piece_id, xform.origin.y, base)) * config.level_height
	var yaw := _snap_yaw(_yaw_of(xform), deg_to_rad(config.grid_rotate_step_deg))
	var at := Vector3(cx, y, cz)
	if config.half_tile_pieces.has(piece_id):
		# A cell that already holds one half only has room for the opposite one.
		var taken := _taken_quarters(_slot_group(piece_id), at)
		for q in 4:
			if taken == _half_quarters(q):
				yaw = float(q + 2) * PI / 2.0
	return Transform3D(Basis(Vector3.UP, wrapf(yaw, -PI, PI)), at)


func _snap_grid_wall(xform: Transform3D) -> Transform3D:
	var g := config.grid_size
	var p := xform.origin
	# Candidate A: edge between cells along Z (wall runs along X, yaw 0). B: edge along X (yaw 90).
	var a := Vector2(roundf(p.x / g) * g, roundf((p.z - g / 2.0) / g) * g + g / 2.0)
	var b := Vector2(roundf((p.x - g / 2.0) / g) * g + g / 2.0, roundf(p.z / g) * g)
	var pxz := Vector2(p.x, p.z)
	var use_a := a.distance_squared_to(pxz) <= b.distance_squared_to(pxz)
	var e := a if use_a else b
	var base := _base_height(e.x, e.y)
	var y := base + float(_level_of("wall", p.y, base)) * config.level_height
	return Transform3D(Basis(Vector3.UP, 0.0 if use_a else PI / 2.0), Vector3(e.x, y, e.y))


## Corner to corner through a cell. Over a triangular tile the long side decides which corners;
## anywhere else the way the piece is turned does.
func _snap_diagonal(xform: Transform3D) -> Transform3D:
	var g := config.grid_size
	var cx := roundf(xform.origin.x / g) * g
	var cz := roundf(xform.origin.z / g) * g
	var base := _base_height(cx, cz)
	var at := Vector3(cx, base + float(_level_of("wall", xform.origin.y, base)) * config.level_height, cz)
	# Yaw 45 and 225 are the same diagonal. The quarter step keeps the usual 90 degree turns off the rounding edge.
	var turn := posmod(floori(_yaw_of(xform) / (PI / 2.0) + 0.25), 2)
	for id: int in _cells.get(_cell_of(at), []):
		var e: Dictionary = _pieces[id]
		var tile: Transform3D = e["xform"]
		if int(e["quarters"]) != ALL_QUARTERS and absf(tile.origin.y - at.y) <= config.shelter_level_tolerance:
			turn = posmod(_quarter_turns(tile), 2)
			break
	return Transform3D(Basis(Vector3.UP, PI / 4.0 + float(turn) * PI / 2.0), at)


## Interior pieces run along a tile edge or through the middle of a tile. The way they are turned
## picks the line unless a crossing one is clearly nearer.
func _snap_partition(xform: Transform3D) -> Transform3D:
	var g := config.grid_size
	var half := g / 2.0
	var p := xform.origin
	var along_x := Vector2(roundf(p.x / g) * g, roundf(p.z / half) * half)
	var along_z := Vector2(roundf(p.x / half) * half, roundf(p.z / g) * g)
	var turned := posmod(roundi(_yaw_of(xform) / (PI / 2.0)), 2) == 1
	var dx := absf(p.z - along_x.y) + (config.partition_turn_bias if turned else 0.0)
	var dz := absf(p.x - along_z.x) + (0.0 if turned else config.partition_turn_bias)
	var use_x := dx < dz or (dx == dz and not turned)
	var e := along_x if use_x else along_z
	var base := _base_height(e.x, e.y)
	var y := base + float(_level_of("wall", p.y, base)) * config.level_height
	return Transform3D(Basis(Vector3.UP, 0.0 if use_x else PI / 2.0), Vector3(e.x, y, e.y))


# A cell is cut by both diagonals into four quarters: 0 = +X, 1 = +Z, 2 = -X, 3 = -Z. Tiles record the
# quarters they cover as bits, so occupancy, shelter and support work the same for squares and triangles.

static func _quarter_turns(xform: Transform3D) -> int:
	return posmod(roundi(_yaw_of(xform) / (PI / 2.0)), 4)


## Quarters under a triangular tile turned `turns` x 90 degrees (unturned it covers -X and -Z).
static func _half_quarters(turns: int) -> int:
	return (1 << posmod(2 - turns, 4)) | (1 << posmod(3 - turns, 4))


func _tile_quarters(piece_id: String, xform: Transform3D) -> int:
	return _half_quarters(_quarter_turns(xform)) if config.half_tile_pieces.has(piece_id) else ALL_QUARTERS


func _quarter_of(pos: Vector3) -> int:
	var cell := _cell_of(pos)
	var d := Vector2(pos.x - float(cell.x) * config.grid_size, pos.z - float(cell.y) * config.grid_size)
	if absf(d.x) >= absf(d.y):
		return 0 if d.x >= 0.0 else 2
	return 1 if d.y >= 0.0 else 3


## Quarters already built on at a tile position, for one slot group ("foundation", "deck").
func _taken_quarters(group: String, at: Vector3) -> int:
	var key := _slot_name(group, at)
	var taken := 0
	for q in 4:
		if _slots.has("%s/%d" % [key, q]):
			taken |= 1 << q
	return taken


## Any foundation, floor or roof whose top is at `pos` (level tolerance applies).
func has_tile_at(pos: Vector3) -> bool:
	var bit := 1 << _quarter_of(pos)
	for id: int in _cells.get(_cell_of(pos), []):
		var e: Dictionary = _pieces[id]
		if int(e["quarters"]) & bit != 0 and absf((e["xform"] as Transform3D).origin.y - pos.y) <= config.shelter_level_tolerance:
			return true
	return false


## Both ends of a floor-bound edge piece need a tile on at least one side.
func _stands_on_floor(piece_id: String, t: Transform3D) -> bool:
	var reach := config.edge_span(config.diagonal_pieces.has(piece_id)) * 0.4
	for end: float in [-reach, reach]:
		if not has_tile_at(t * Vector3(end, 0, 0.2)) and not has_tile_at(t * Vector3(end, 0, -0.2)):
			return false
	return true


## Placement help: the way a triangular tile most likely wants to face when aimed at `pos`. It follows a
## triangle below it, else lays its short sides against neighbouring tiles, else keeps `yaw`.
func suggest_yaw(piece_id: String, pos: Vector3, yaw: float) -> float:
	if not config.half_tile_pieces.has(piece_id):
		return yaw
	var at := snap_transform(piece_id, Transform3D(Basis(Vector3.UP, yaw), pos))
	var aimed := 1 << _quarter_of(Vector3(pos.x, at.origin.y, pos.z))
	var below := -INF
	var found := yaw
	var on_half := false
	var follows_aim := false
	for id: int in _cells.get(_cell_of(at.origin), []):
		var e: Dictionary = _pieces[id]
		var tile: Transform3D = e["xform"]
		if tile.origin.y > at.origin.y - config.shelter_level_tolerance or tile.origin.y < below - 0.01:
			continue
		var level_below := tile.origin.y > below + 0.01
		var under_aim := int(e["quarters"]) & aimed != 0
		if level_below or (under_aim and not follows_aim):
			below = maxf(below, tile.origin.y)
			follows_aim = under_aim
			on_half = int(e["quarters"]) != ALL_QUARTERS
			found = _yaw_of(tile)
	if on_half:
		return found
	var group := _slot_group(piece_id)
	var touching := 0
	var steps: Array[Vector3] = [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]
	for q in 4:
		if _taken_quarters(group, at.origin + steps[q] * config.grid_size) & (1 << ((q + 2) % 4)) != 0:
			touching |= 1 << q
	var start := posmod(roundi(yaw / (PI / 2.0)), 4)
	var best := start
	var best_score := 0
	for i in 4:
		var turns := (start + i) % 4
		var shared := _half_quarters(turns) & touching
		var score := (shared & 1) + (shared >> 1 & 1) + (shared >> 2 & 1) + (shared >> 3 & 1)
		if score > best_score:
			best_score = score
			best = turns
	return yaw if best_score == 0 else float(best) * PI / 2.0


func _level_of(piece_id: String, y: float, base: float) -> int:
	var min_level := config.deck_min_level if config.deck_pieces.has(piece_id) else 0
	return clampi(roundi((y - base) / config.level_height), min_level, config.max_levels)


func _foundation_cell(x: float, z: float) -> Vector2i:
	var width := maxf(0.01, config.neighbor_range)
	return Vector2i(floori(x / width), floori(z / width))


## Foundation top height near (x, z): the nearest foundation within neighbor_range, else terrain.
func _base_height(x: float, z: float) -> float:
	var best_id := -1
	var best_d := INF
	var cell := _foundation_cell(x, z)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var nearby := cell + Vector2i(dx, dz)
			if not _foundation_cells.has(nearby):
				continue
			for id: int in _foundation_cells[nearby]:
				var o: Vector3 = (_pieces[id]["xform"] as Transform3D).origin
				var d := Vector2(o.x - x, o.z - z).length()
				if d > config.neighbor_range:
					continue
				if d < best_d - 0.001 or (absf(d - best_d) <= 0.001 and id < best_id):
					best_id = id
					best_d = d
	if best_id >= 0:
		return (_pieces[best_id]["xform"] as Transform3D).origin.y
	return _terrain_height(x, z) + config.foundation_terrain_offset


func _terrain_height(x: float, z: float) -> float:
	if height_provider.is_valid():
		return float(height_provider.call(x, z))
	return world.get_height(x, z) if world != null else 0.0


static func _yaw_of(xform: Transform3D) -> float:
	return atan2(xform.basis.z.x, xform.basis.z.z)


static func _snap_yaw(yaw: float, step: float) -> float:
	return roundf(yaw / step) * step


func _cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(roundi(pos.x / config.grid_size), roundi(pos.z / config.grid_size))


func _slot_group(piece_id: String) -> String:
	if config.deck_pieces.has(piece_id):
		return "deck"
	if config.wall_pieces.has(piece_id):
		return "wall"
	return "foundation" if config.foundation_pieces.has(piece_id) else piece_id


static func _slot_name(group: String, o: Vector3) -> String:
	return "%s|%d,%d,%d" % [group, roundi(o.x * 4.0), roundi(o.y * 4.0), roundi(o.z * 4.0)]


func _slot_key(piece_id: String, xform: Transform3D) -> String:
	return _slot_name(_slot_group(piece_id), xform.origin)


## Every slot a piece fills: tiles take one per quarter of the cell, everything else a single one.
func _slot_keys(piece_id: String, xform: Transform3D) -> PackedStringArray:
	var key := _slot_key(piece_id, xform)
	if not config.foundation_pieces.has(piece_id) and not config.deck_pieces.has(piece_id):
		return PackedStringArray([key])
	var quarters := _tile_quarters(piece_id, xform)
	var out := PackedStringArray()
	for q in 4:
		if quarters & (1 << q) != 0:
			out.append("%s/%d" % [key, q])
	return out


func _is_slot_taken(piece_id: String, xform: Transform3D) -> bool:
	for key: String in _slot_keys(piece_id, xform):
		if _slots.has(key):
			return true
	return false


# --- Validation ------------------------------------------------------------------------------------

## "" if `player_key` may place `piece_id` at `xform` (unlocked, affordable, no overlap...), else a reason.
func check_place(player_key: String, piece_id: String, xform: Transform3D, moving: int = 0) -> String:
	var def := Content.get_build_piece(piece_id)
	if def == null:
		return "Unknown piece"
	var carried := def.deploy_item != ""
	if not def.buildable and not carried:
		return "Can't be built"
	if moving == 0 and not carried and not world.unlocks.is_build_piece_unlocked(player_key, piece_id):
		return "Blueprint not unlocked"
	if def.scene_path == "":
		return "Piece not available yet"
	var inv := world.inventory.get_player_inventory(player_key)
	if inv == null:
		return "No inventory"
	if config.require_build_tool and not carried and inv.count_of(config.build_tool_item) <= 0:
		return "Requires a builder tool"
	if moving == 0 and not inv.has_items(def.cost):
		return "Not enough materials"
	var player := world.players.get_player_by_key(player_key)
	if player == null:
		return "No player"
	if not xform.is_finite():
		return "Invalid position"
	if moving != 0:
		if not _pieces.has(moving) or _pieces[moving].piece != piece_id or not get_piece_node(moving) is Machine or def.snap != BuildPieceDef.Snap.FREE:
			return "Only freestanding machines can move"
		if get_piece_node(moving) is Vehicle:
			return "Drive it where you want it"
		if _pieces[moving].owner != player_key or player_key == config.pod_owner:
			return "Only the original builder can move this"
		if player.global_position.distance_to(get_piece_transform(moving).origin) > config.deconstruct_range:
			return "Move closer to the machine"
	var t := snap_transform(piece_id, xform)
	if player.global_position.distance_to(t.origin) > config.place_range:
		return "Too far away"
	if def.snap != BuildPieceDef.Snap.FREE and _is_slot_taken(piece_id, t):
		return "Already built here"
	if config.floor_bound_pieces.has(piece_id) and not _stands_on_floor(piece_id, t):
		return "Needs a floor under it"
	var blocked := _protected_space(piece_id, t)
	if not blocked.is_empty():
		return blocked
	if _overlaps(piece_id, t, config.player_mask):
		return "Blocked by a player"
	if def.snap == BuildPieceDef.Snap.FREE and _overlaps(piece_id, t, config.structure_mask, moving):
		return "Blocked by a structure"
	return MachinePlacement.check(world, def, t)


## The same rule runs in the placement preview and before server payment.
## Test the actual rotated footprint, including thin walls crossing an approach.
func _protected_space(piece_id: String, t: Transform3D) -> String:
	var bounds := t * _get_bounds(piece_id)
	var pod := world.environment.get_pod_transform()
	var exit := pod * AABB(Vector3(-1.12, -0.45, 0.9), Vector3(2.24, 2.9, 2.65))
	if bounds.intersects(exit):
		return "Keep the pod hatch clear"
	if WreckInterior.blocks_way(WreckInterior.frame(world.environment), bounds):
		return "Keep the way through the wreck clear"
	if world.story != null:
		for at: Vector3 in world.story.pickup_positions.values():
			if bounds.intersects(AABB(at - Vector3(0.85, 0.4, 0.85), Vector3(1.7, 2.4, 1.7))):
				return "Leave room to reach the recorder"
		for spot: Vector3 in world.story.story_circles():
			if Vector2(spot.x, spot.y).distance_to(Vector2(clampf(spot.x, bounds.position.x, bounds.end.x),
					clampf(spot.y, bounds.position.z, bounds.end.z))) < spot.z:
				return "Someone else uses this ground"
	if world.unlocks != null:
		for entry: Dictionary in ScanProps.LAYOUT:
			var scan: Dictionary = world.unlocks.scannable_instances.get(entry.key, {})
			if scan.is_empty():
				continue
			var pos: Vector3 = scan.pos
			if bounds.intersects(AABB(pos - Vector3(1.55, 0.4, 1.55), Vector3(3.1, 2.85, 3.1))):
				return "Keep the scan site accessible"
	return ""


func _overlaps(piece_id: String, t: Transform3D, mask: int, moving: int = 0) -> bool:
	if world == null or not world.is_inside_tree():
		return false
	var b := _get_bounds(piece_id)
	var q := PhysicsShapeQueryParameters3D.new()
	var exact: Shape3D = _query_shapes.get(piece_id)
	if exact != null:
		q.shape = exact
		q.transform = t
	else:
		_query_shape.size = (b.size - Vector3.ONE * config.overlap_margin * 2.0).max(Vector3.ONE * 0.05)
		q.shape = _query_shape
		q.transform = Transform3D(t.basis, t * b.get_center())
	q.collision_mask = mask
	if moving != 0:
		q.exclude = [(get_piece_node(moving) as Machine).get_rid()]
	return not world.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Local-space bounds of a piece, from its scene (cached).
func _get_bounds(piece_id: String) -> AABB:
	if _bounds_cache.has(piece_id):
		return _bounds_cache[piece_id]
	var result := AABB(-config.default_free_bounds / 2.0, config.default_free_bounds)
	var def := Content.get_build_piece(piece_id)
	var scene := load(def.scene_path) as PackedScene if def != null and def.scene_path != "" else null
	if scene != null:
		var inst := scene.instantiate() as Node3D
		if inst != null:
			if inst.has_method("get_local_bounds"):
				result = inst.call("get_local_bounds")
				if inst is StructurePiece:
					_query_shapes[piece_id] = (inst as StructurePiece).get_query_shape(config.overlap_margin)
			else:
				var merged := false
				for n: Node in inst.find_children("*", "CollisionShape3D", true, false):
					var cs := n as CollisionShape3D
					if cs.shape is CylinderShape3D:
						var cylinder := cs.shape as CylinderShape3D
						var half := Vector3(cylinder.radius, cylinder.height * 0.5, cylinder.radius)
						var local := cs.transform * AABB(-half, half * 2.0)
						result = result.merge(local) if merged else local
						merged = true
						continue
					var box := cs.shape as BoxShape3D
					if box == null:
						continue
					var xf := cs.transform
					var p := cs.get_parent()
					while p != null and p != inst:
						xf = (p as Node3D).transform * xf
						p = p.get_parent()
					for i in 8:
						var corner := Vector3(
							box.size.x * (0.5 if i & 1 else -0.5),
							box.size.y * (0.5 if i & 2 else -0.5),
							box.size.z * (0.5 if i & 4 else -0.5))
						var wp := xf * corner
						result = AABB(wp, Vector3.ZERO) if not merged else result.expand(wp)
						merged = true
			inst.free()
	_bounds_cache[piece_id] = result
	return result


# --- Placement / removal ---------------------------------------------------------------------------

func request_move(id: int, destination: Transform3D) -> void:
	_srv_move.rpc_id(1, id, destination)


@rpc("any_peer", "call_local", "reliable")
func _srv_move(id: int, destination: Transform3D) -> void:
	if not is_server() or not destination.is_finite() or not _pieces.has(id):
		return
	var key := sender_key()
	if key.is_empty() or world.survival.is_dead(key):
		return
	var piece: String = _pieces[id].piece
	var reason := check_place(key, piece, destination, id)
	if not reason.is_empty():
		_reject(key, reason)
		return
	var changes := {}
	changes[id] = snap_transform(piece, destination)
	_cl_moves.rpc(changes)


@rpc("authority", "call_local", "reliable")
func _cl_moves(changes: Dictionary) -> void:
	var refresh := false
	for id: int in changes:
		var destination: Transform3D = changes[id]
		_moves[id] = destination
		var machine := get_piece_node(id) as Machine
		if machine == null or not _pieces.has(id):
			continue
		_pieces[id].xform = destination
		machine.global_transform = destination
		machine.reset_physics_interpolation()
		if machine is ExtractorMachine and is_server():
			machine.rescan_after_move()
		if _placer != null and _placer.moving == id:
			cancel_placement()
		refresh = true
	if refresh:
		world.power._recompute()


## Client: ask the server to place a piece (pays cost from the caller's inventory).
func request_place(piece_id: String, xform: Transform3D) -> void:
	_srv_place.rpc_id(1, piece_id, xform)


@rpc("any_peer", "call_local", "reliable")
func _srv_place(piece_id: String, xform: Transform3D) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or not xform.origin.is_finite():
		return
	var snapped := snap_transform(piece_id, xform)
	var reason := check_place(key, piece_id, snapped)
	if reason != "":
		_reject(key, reason)
		return
	var def := Content.get_build_piece(piece_id)
	if not world.inventory.server_take(InventoryService.player_inv_id(key), def.cost):
		_reject(key, "Not enough materials")
		return
	var placed := server_place(piece_id, snapped, key)
	if placed == 0:
		for item: Variant in def.cost:
			world.inventory.server_give(key, str(item), int(def.cost[item]))
		_reject(key, "Could not place")
		return
	if def.deploy_item != "":
		return   # packed up through its own panel, not undone
	_undo[key] = {"id": placed, "expires": _undo_clock + config.undo_seconds}


func _physics_process(delta: float) -> void:
	if (_by_piece.has("sensor_door") and not _by_piece["sensor_door"].is_empty()) or not _cycling.is_empty() or not _sealing.is_empty():
		if is_server():
			_update_doors(delta)
	if not _undo.is_empty():
		_undo_clock += delta


func request_undo() -> void:
	_srv_undo.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _srv_undo() -> void:
	if not is_server():
		return
	var key := sender_key()
	if key.is_empty():
		return
	if not _undo.has(key) or _undo_clock >= float(_undo[key].expires):
		_undo.erase(key)
		_reject(key, "No recent placement")
		return
	var id := int(_undo[key].id)
	if not _pieces.has(id) or _pieces[id].owner != key:
		_undo.erase(key)
		return
	_try_remove(key, id, true)


## Server: place without cost checks (loading, tests, bots). The transform is used as given
## (call snap_transform first if needed). Returns the new entity id (or 0).
func server_place(piece_id: String, xform: Transform3D, owner_key: String = "", state: Dictionary = {}) -> int:
	if not is_server():
		return 0
	return _place_with_id(world.new_entity_id(), piece_id, xform, owner_key, state)


func _place_with_id(id: int, piece_id: String, xform: Transform3D, owner_key: String, state: Dictionary) -> int:
	if not is_server() or id <= 0:
		return 0
	var def := Content.get_build_piece(piece_id)
	if def == null or def.scene_path == "":
		push_warning("BuildService: cannot place '%s' (unknown piece or no scene)" % piece_id)
		return 0
	var spawner: MultiplayerSpawner = _container.get_meta("spawner")
	spawner.spawn({"id": id, "piece": piece_id, "xform": Codec.xform(xform), "owner": owner_key, "state": state})
	var node := get_piece_node(id)
	if node == null:
		return 0
	if not state.is_empty() and node.has_method("deserialize_entity"):
		node.call("deserialize_entity", state)
	return id


## Server: places the escape pod's built-in fixtures (config.pod_fixtures: locker, workbench, bunk) in
## the pod frame, owned by config.pod_owner. Runs once per world; they replicate and save like any piece.
func server_fit_pod() -> void:
	if not is_server() or _pod_fitted:
		return
	_pod_fitted = true
	var env: Node = world.environment
	if env == null or not env.has_method("get_pod_transform"):
		return
	var pod: Transform3D = env.call("get_pod_transform")
	for f: Dictionary in config.pod_fixtures:
		var angle := deg_to_rad(float(f.get("angle_deg", 0.0)))
		var local := Transform3D(Basis(Vector3.UP, angle + PI + deg_to_rad(float(f.get("yaw_deg", 0.0)))),
			Basis(Vector3.UP, angle) * Vector3.BACK * float(f.get("distance", 0.0)))
		var id := server_place(str(f.get("piece", "")), pod * local, config.pod_owner)
		_stock_fixture(id, f.get("contents", {}))


## Server: the starter kit in a pod fixture's container (only when the pod is fitted, so once per world;
## from then on it saves and loads like any container's contents).
func _stock_fixture(entity_id: int, contents: Dictionary) -> void:
	if entity_id <= 0 or contents.is_empty() or world.inventory == null:
		return
	var inv: Inventory = world.inventory.get_inventory(InventoryService.container_inv_id(entity_id))
	if inv == null:
		push_warning("BuildService: pod fixture %d has no container for its contents" % entity_id)
		return
	for item_id: Variant in contents:
		if Content.has_item(str(item_id)):
			inv.add(str(item_id), int(contents[item_id]))
	world.inventory.server_changed(inv.inventory_id)


## Entity ids of the escape pod's fixtures, piece id -> entity id (every peer).
func get_pod_fixtures() -> Dictionary:
	var out: Dictionary = {}
	for id: int in _pieces:
		if str(_pieces[id]["owner"]) == config.pod_owner:
			out[str(_pieces[id]["piece"])] = id
	return out


## Client: ask the server to remove a piece and refund its cost.
func request_deconstruct(entity_id: int) -> void:
	_srv_deconstruct.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_deconstruct(entity_id: int) -> void:
	if not is_server():
		return
	_try_remove(sender_key(), entity_id, false)


func _try_remove(key: String, entity_id: int, undo: bool) -> void:
	if key == "" or not _pieces.has(entity_id) or world.survival.is_dead(key):
		return
	var player := world.players.get_player_by_key(key)
	var inv := world.inventory.get_player_inventory(key)
	if player == null or inv == null:
		return
	var def := Content.get_build_piece(str(_pieces[entity_id]["piece"]))
	if def != null and not def.buildable:
		_reject(key, "Part of the escape pod" if def.deploy_item == "" else "Open it with E to pack it up")
		return
	if config.require_build_tool and inv.count_of(config.build_tool_item) <= 0:
		_reject(key, "Requires a builder tool")
		return
	if player.global_position.distance_to(get_piece_transform(entity_id).origin) > config.deconstruct_range:
		_reject(key, "Too far away")
		return
	var vehicle := get_piece_node(entity_id) as Vehicle
	if vehicle != null and (vehicle.is_occupied() or vehicle.has_standing()):
		_reject(key, "Somebody is in it")
		return
	if undo:
		_undo.erase(key)
	server_remove(entity_id, key, undo)


## Server: remove a piece; refund to `refund_to_key` if not "".
func server_remove(entity_id: int, refund_to_key: String = "", full_refund: bool = false) -> void:
	if not is_server() or not _pieces.has(entity_id):
		return
	var node := get_piece_node(entity_id)
	var piece_id: String = _pieces[entity_id]["piece"]
	if node != null:
		_rescue_contents(node, refund_to_key)
	if node != null and node.has_method("on_removed"):
		node.call("on_removed")
	if refund_to_key != "":
		var def := Content.get_build_piece(piece_id)
		if def != null:
			for item: Variant in def.cost:
				var n := int(def.cost[item]) if full_refund else floori(float(def.cost[item]) * def.refund_ratio)
				if n > 0:
					world.inventory.server_give(refund_to_key, str(item), n)
	_unregister(entity_id)
	if node != null:
		node.queue_free()


## Server: a crate or machine being removed hands its contents to `to_key` (overflow falls at their
## feet) or, with no player, spills them as pickups where it stood. Nothing is destroyed.
func _rescue_contents(node: Node3D, to_key: String) -> void:
	if not node.has_method("get_inventory_ids"):
		return
	var ids: PackedStringArray = node.call("get_inventory_ids")
	for inv_id: String in ids:
		var inv := world.inventory.get_inventory(inv_id)
		if inv == null:
			continue
		var counts := inv.to_counts()
		inv.clear()
		world.inventory.server_changed(inv_id)
		for item: String in counts:
			if to_key != "" and world.players.get_player_by_key(to_key) != null:
				world.inventory.server_give(to_key, item, int(counts[item]))
			else:
				world.inventory.server_spawn_pickup(item, int(counts[item]), node.global_position + Vector3.UP * config.rescue_drop_lift)


## Server: a short message for one player (their HUD message line).
func server_notify(key: String, text: String) -> void:
	if is_server():
		_reject(key, text)


func _reject(key: String, reason: String) -> void:
	var peer := peer_for_key(key)
	if peer == multiplayer.get_unique_id():
		_notify_rejected(reason)
	elif peer > 0:
		_cl_rejected.rpc_id(peer, reason)


@rpc("authority", "call_remote", "reliable")
func _cl_rejected(reason: String) -> void:
	_notify_rejected(reason)


func _notify_rejected(reason: String) -> void:
	placement_rejected.emit(reason)
	if world != null:
		world.request_ui("message", {"text": reason})


# --- Doors -----------------------------------------------------------------------------------------

## Client: toggle a door open/closed.
func request_toggle_door(entity_id: int) -> void:
	_srv_toggle_door.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_toggle_door(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var node := get_piece_node(entity_id)
	var player := world.players.get_player_by_key(key) if key != "" else null
	if node == null or player == null or not node.has_method("set_open"):
		return
	if player.global_position.distance_to(node.global_position) > config.door_interact_range:
		return
	var door := node as DoorPiece
	if door == null or world.survival.is_dead(key):
		return
	if door.is_open:
		if _near_door(door, 0.63):
			_reject(key, "Doorway occupied")
			return
		door.hold_closed = door.mode == DoorPiece.Mode.SENSOR
		_set_door(entity_id, false)
	elif door.mode == DoorPiece.Mode.AIRLOCK:
		_cycle_airlock(entity_id, key)
	else:
		door.hold_closed = false
		_set_door(entity_id, true)


func _set_door(id: int, opened: bool) -> void:
	var door := get_piece_node(id) as DoorPiece
	if door == null or opened == door.is_open:
		return
	door.clear_time = 0.0
	if opened:
		_sealing.erase(id)
	elif door.mode == DoorPiece.Mode.AIRLOCK:
		_sealing[id] = config.door_slide_time
	_cl_piece_state.rpc(id, {"open": opened})


func _near_door(door: DoorPiece, depth: float) -> bool:
	for player in world.players.get_all_players():
		if world.survival.is_dead(player.player_key):
			continue
		var p := door.to_local(player.global_position)
		if absf(p.z) < depth and absf(p.x) < config.door_width * 0.5 + 0.36 and p.y > -1.6 and p.y < config.door_height:
			return true
	return false


## Opposite wall slots one tile apart form a vestibule. Check both sides
## so a line of three gates cannot accidentally open an adjacent pair.
func _opposite_gates(door: DoorPiece) -> Array[int]:
	var ids: Array[int] = []
	for side: float in [-1.0, 1.0]:
		var xf := door.global_transform
		xf.origin += xf.basis.z * config.grid_size * side
		var other := int(_slots.get(_slot_key("airlock", xf), 0))
		if other != 0 and _pieces[other].piece == "airlock":
			ids.append(other)
	return ids


func _cycle_airlock(id: int, key: String) -> void:
	var door := get_piece_node(id) as DoorPiece
	var opposite := _opposite_gates(door)
	for other in opposite:
		var gate := get_piece_node(other) as DoorPiece
		if gate.is_open and _near_door(gate, 0.63):
			_reject(key, "Far doorway occupied")
			return
	var delay := 0.0
	for other in opposite:
		_cycling.erase(other)
		_set_door(other, false)
		delay = maxf(delay, float(_sealing.get(other, 0.0)))
	if delay > 0.0:
		_cycling[id] = delay + 0.15
	else:
		_cycling.erase(id)
		_set_door(id, true)


func _update_doors(delta: float) -> void:
	for id: int in _sealing.keys():
		_sealing[id] -= delta
		if _sealing[id] <= 0.0:
			_sealing.erase(id)
	for id: int in _cycling.keys():
		_cycling[id] -= delta
		if _cycling[id] <= 0.0:
			_cycling.erase(id)
			_set_door(id, true)
	_sensor_clock += delta
	if _sensor_clock < SENSOR_STEP:
		return
	var elapsed := _sensor_clock
	_sensor_clock = 0.0
	for id: int in _by_piece.get("sensor_door", {}):
		var door := get_piece_node(id) as DoorPiece
		if door == null:
			continue
		if _near_door(door, 2.1 if door.is_open else 1.72):
			door.clear_time = 0.0
			if not door.hold_closed and not door.is_open:
				_set_door(id, true)
		else:
			door.hold_closed = false
			door.clear_time += elapsed
			if door.is_open and door.clear_time >= SENSOR_HOLD:
				_set_door(id, false)


@rpc("authority", "call_local", "reliable")
func _cl_piece_state(entity_id: int, state: Dictionary) -> void:
	_apply_state(entity_id, state)


@rpc("authority", "call_remote", "reliable")
func _cl_state_snapshot(states: Dictionary) -> void:
	for id: Variant in states:
		_apply_state(int(id), states[id])


func _apply_state(entity_id: int, state: Dictionary) -> void:
	var node := get_piece_node(entity_id)
	if node == null:
		_pending_states[entity_id] = state
	elif node.has_method("apply_replicated_state"):
		node.call("apply_replicated_state", state)


# --- Spawning / registry (every peer) -------------------------------------------------------------

func _spawn_piece(data: Dictionary) -> Node:
	var id := int(data["id"])
	var piece_id := str(data["piece"])
	var def := Content.get_build_piece(piece_id)
	var root: Node3D = null
	if def != null and def.scene_path != "":
		var scene := load(def.scene_path) as PackedScene
		if scene != null:
			root = scene.instantiate() as Node3D
	if root == null:
		push_warning("BuildService: no scene for piece '%s', using placeholder" % piece_id)
		root = Node3D.new()
	var xform: Transform3D = _moves.get(id, Codec.to_xform(data["xform"]))
	root.name = "P%d" % id
	root.set_meta("entity_id", id)
	root.set_meta("piece_id", piece_id)
	root.transform = xform
	_register(id, piece_id, xform, str(data.get("owner", "")))
	root.tree_exited.connect(_unregister.bind(id))
	root.ready.connect(_on_piece_ready.bind(root, id, piece_id, data.get("state", {})), CONNECT_ONE_SHOT)
	return root


func _on_piece_ready(root: Node3D, id: int, piece_id: String, state: Dictionary) -> void:
	if root is StructurePiece:
		root.fit_supports(_terrain_height)
	if root is StructurePiece:
		var coat := str(_finishes.get(id, state.get("coat", "") if is_server() else ""))
		if not coat.is_empty() and StructurePiece.valid_finish(coat):
			_set_coat(id, coat)
	if root.has_method("on_placed"):
		root.call("on_placed", world, id)
	if root.has_method("apply_replicated_state"):
		if not state.is_empty():
			root.call("apply_replicated_state", state)
		if _pending_states.has(id):
			root.call("apply_replicated_state", _pending_states[id])
	_pending_states.erase(id)
	piece_placed.emit(id, piece_id)


func _register(id: int, piece_id: String, xform: Transform3D, owner_key: String) -> void:
	if not _by_piece.has(piece_id):
		_by_piece[piece_id] = {}
	_by_piece[piece_id][id] = true
	_pieces[id] = {"piece": piece_id, "xform": xform, "owner": owner_key, "quarters": _tile_quarters(piece_id, xform)}
	if piece_id == config.tether_piece_id or config.tether_anchor_pieces.has(piece_id):
		_tethers_dirty = true
	var def := Content.get_build_piece(piece_id)
	if def == null:
		return
	if def.snap == BuildPieceDef.Snap.GRID_FLOOR or def.snap == BuildPieceDef.Snap.GRID_WALL:
		for key: String in _slot_keys(piece_id, xform):
			_slots[key] = id
	if config.foundation_pieces.has(piece_id):
		var bucket := _foundation_cell(xform.origin.x, xform.origin.z)
		if not _foundation_cells.has(bucket):
			_foundation_cells[bucket] = {}
		_foundation_cells[bucket][id] = true
	if config.shelter_floor_pieces.has(piece_id) or config.shelter_roof_pieces.has(piece_id):
		var cell := _cell_of(xform.origin)
		var list: Array = _cells.get(cell, [])
		list.append(id)
		_cells[cell] = list


func _unregister(id: int) -> void:
	_finishes.erase(id)
	_cycling.erase(id)
	_sealing.erase(id)
	_moves.erase(id)
	if _placer != null and _placer.moving == id:
		cancel_placement()
	if not _pieces.has(id):
		return
	var e: Dictionary = _pieces[id]
	if _undo.has(e.owner) and _undo[e.owner].id == id:
		_undo.erase(e.owner)
	var xform: Transform3D = e["xform"]
	for key: String in _slot_keys(e["piece"], xform):
		if _slots.get(key, 0) == id:
			_slots.erase(key)
	var bucket := _foundation_cell(xform.origin.x, xform.origin.z)
	if _foundation_cells.has(bucket):
		_foundation_cells[bucket].erase(id)
		if _foundation_cells[bucket].is_empty():
			_foundation_cells.erase(bucket)
	var cell := _cell_of(xform.origin)
	if _cells.has(cell):
		var list: Array = _cells[cell]
		list.erase(id)
		if list.is_empty():
			_cells.erase(cell)
	if e["piece"] == config.tether_piece_id or config.tether_anchor_pieces.has(e["piece"]):
		_tethers_dirty = true
	_by_piece[e["piece"]].erase(id)
	_pieces.erase(id)
	_pending_states.erase(id)
	piece_removed.emit(id)


# --- Client-side placement mode (local player only) ------------------------------------------------

## Enter placement mode with a ghost preview for piece_id (the BuildPlacer handles input).
func begin_placement(piece_id: String, moving: int = 0) -> void:
	cancel_placement()
	if not Content.has_build_piece(piece_id) or world == null or world.get_local_player() == null \
			or world.get_local_player().is_remote():
		return
	_placer = BuildPlacer.new()
	_placer.name = "BuildPlacer"
	_placer.setup(self, piece_id)
	_placer.moving = moving
	add_child(_placer)
	placement_changed.emit(true, piece_id)


func cancel_placement() -> void:
	if _placer == null:
		return
	var placer := _placer
	_placer = null
	placer.queue_free()
	placement_changed.emit(false, "")


func is_placing() -> bool:
	return _placer != null


func get_placing_piece() -> String:
	return _placer.piece_id if _placer != null else ""


## Aim ray from the player's camera against world + structures. Returns the intersect_ray result
## (empty dictionary when nothing was hit within range).
func aim_raycast(player: Player, moving: int = 0) -> Dictionary:
	var from := player.get_aim_origin()
	var q := PhysicsRayQueryParameters3D.create(from, from + player.get_aim_direction() * config.aim_range, config.aim_mask)
	q.exclude = [player.get_rid()]
	if moving != 0 and get_piece_node(moving) is Machine:
		q.exclude = [player.get_rid(), (get_piece_node(moving) as Machine).get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q)


## Entity id of the piece the local player aims at (0 if none).
func get_aimed_piece_id(player: Player) -> int:
	var hit := aim_raycast(player)
	var n := hit.get("collider") as Node
	while n != null:
		if n.has_meta("entity_id"):
			return int(n.get_meta("entity_id"))
		n = n.get_parent()
	return 0


func _unhandled_input(event: InputEvent) -> void:
	if not is_moving() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Z and event.is_command_or_control_pressed() and world != null:
		var local := world.get_local_player()
		if local != null and local.is_local() and not local.is_input_blocked() and local.held_item_id == config.build_tool_item:
			get_viewport().set_input_as_handled()
			if _placer != null:
				_placer.stop_painting()
			request_undo()
		return
	if is_placing() or world == null or not event.is_action_pressed("deconstruct"):
		return
	var player := world.get_local_player()
	if player == null or not player.is_local():
		return
	if config.require_build_tool and player.held_item_id != config.build_tool_item:
		return
	var id := get_aimed_piece_id(player)
	if _pieces.has(id) and not player.is_input_blocked():
		if event is InputEventWithModifiers and event.shift_pressed:
			get_viewport().set_input_as_handled()
			var def := Content.get_build_piece(_pieces[id].piece)
			if not get_piece_node(id) is Machine or not def.buildable or def.snap != BuildPieceDef.Snap.FREE:
				_notify_rejected("Only freestanding machines can move")
			elif _pieces[id].owner != player.player_key:
				_notify_rejected("Only the original builder can move this")
			else:
				begin_placement(_pieces[id].piece, id)
			return
		request_deconstruct(id)


func is_moving() -> bool:
	return _placer != null and _placer.moving != 0


func can_select_machine(id: int, key: String) -> bool:
	if not _pieces.has(id) or _pieces[id].owner != key:
		return false
	var def := Content.get_build_piece(_pieces[id].piece)
	return def != null and def.buildable and def.snap == BuildPieceDef.Snap.FREE and get_piece_node(id) is Machine \
			and not get_piece_node(id) is Vehicle


func placement_summary() -> String:
	if _placer == null:
		return ""
	var def := Content.get_build_piece(_placer.piece_id)
	var inv := world.inventory.get_local_inventory()
	if def == null or inv == null:
		return ""
	if _placer.moving != 0:
		return "Move " + def.display_name + "    " + _placer.reason()
	var stock := PackedStringArray()
	for id: String in def.cost:
		stock.append("%s %d/%d" % [Content.item_name(id), inv.count_of(id), def.cost[id]])
	var state := _placer.reason()
	var hint := AtmosphericProcessor.placement_hint(world, Content.get_machine(def.machine_id), _placer.get_snapped_transform().origin)
	return def.display_name + "    " + ("   ".join(stock) if state in ["", "Not enough materials"] else state) + ("    " + hint if hint != "" else "")


## The console supplies its own position on the host. A caller never supplies target IDs.
func finish_targets(owner: String, center: Vector3) -> Array[int]:
	var ids: Array[int] = []
	for id: int in _pieces:
		var e: Dictionary = _pieces[id]
		if e.owner == owner and center.distance_squared_to(e.xform.origin) <= FINISH_RADIUS * FINISH_RADIUS and get_piece_node(id) is StructurePiece:
			ids.append(id)
	return ids


func server_paint(owner: String, center: Vector3, code: String) -> int:
	if not is_server() or owner.is_empty() or owner == config.pod_owner or not StructurePiece.valid_finish(code):
		return 0
	var changes := {}
	for id in finish_targets(owner, center):
		changes[id] = code
	if not changes.is_empty():
		_cl_finish.rpc(changes)
	return changes.size()


@rpc("authority", "call_local", "reliable")
func _cl_finish(changes: Dictionary) -> void:
	for id: int in changes:
		_set_coat(id, changes[id])
	# Do not retain unused materials after repainting an entire room.
	var used := {}
	for coat: String in _finishes.values():
		used[coat] = true
	for coat: String in _coat_materials.keys():
		if not used.has(coat):
			_coat_materials.erase(coat)


func _set_coat(id: int, code: String) -> void:
	if code.is_empty():
		_finishes.erase(id)
	else:
		_finishes[id] = code
	var piece := get_piece_node(id) as StructurePiece
	if piece == null or DisplayServer.get_name() == "headless":
		return
	if not code.is_empty() and not _coat_materials.has(code):
		_coat_materials[code] = StructurePiece.finish_material(code)
	piece.apply_finish(_coat_materials.get(code))
