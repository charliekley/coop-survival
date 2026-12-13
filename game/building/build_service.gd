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
var _foundations: Dictionary = {}
## Oxygen tethers (see TetherNetwork). Rebuilt lazily on every peer when pieces change.
var tethers: TetherNetwork = TetherNetwork.new()
var _tethers_dirty: bool = false
var _tether_lines: MeshInstance3D
var _pending_states: Dictionary = {}
var _bounds_cache: Dictionary = {}
var _query_shape: BoxShape3D = BoxShape3D.new()
var _placer: BuildPlacer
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


## Used by InventoryService (if it registers a locator): world position of a container/machine inventory.
## Returns a Vector3, or null when the inventory does not belong to a piece.
func get_container_position(inventory_id: String) -> Variant:
	var parts := inventory_id.split(":")
	if parts.size() < 2 or (parts[0] != "container" and parts[0] != "machine"):
		return null
	var id := int(parts[1])
	return (_pieces[id]["xform"] as Transform3D).origin if _pieces.has(id) else null


## True where a foundation/floor lies below (<= 3.5 m) and a roof/floor above (<= 4.5 m) in the same
## grid cell. Pure registry lookup: works headless without physics.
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


func is_enclosed(pos: Vector3) -> bool:
	var ids: Array = _cells.get(_cell_of(pos), [])
	var below := false
	var above := false
	for id: int in ids:
		var e: Dictionary = _pieces[id]
		var piece_id: String = e["piece"]
		var dy := pos.y - (e["xform"] as Transform3D).origin.y
		if config.shelter_floor_pieces.has(piece_id) and dy >= -config.shelter_level_tolerance and dy <= config.shelter_below_range:
			below = true
		if config.shelter_roof_pieces.has(piece_id) and dy < 0.0 and -dy <= config.shelter_above_range:
			above = true
		if below and above:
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
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, y, cz))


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


func _level_of(piece_id: String, y: float, base: float) -> int:
	var min_level := config.deck_min_level if config.deck_pieces.has(piece_id) else 0
	return clampi(roundi((y - base) / config.level_height), min_level, config.max_levels)


## Foundation top height near (x, z): the nearest foundation within neighbor_range, else terrain.
func _base_height(x: float, z: float) -> float:
	var best_id := -1
	var best_d := INF
	for id: int in _foundations:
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


func _slot_key(piece_id: String, xform: Transform3D) -> String:
	var group := piece_id
	if config.deck_pieces.has(piece_id):
		group = "deck"
	elif config.wall_pieces.has(piece_id):
		group = "wall"
	var o := xform.origin
	return "%s|%d,%d,%d" % [group, roundi(o.x * 4.0), roundi(o.y * 4.0), roundi(o.z * 4.0)]


# --- Validation ------------------------------------------------------------------------------------

## "" if `player_key` may place `piece_id` at `xform` (unlocked, affordable, no overlap...), else a reason.
func check_place(player_key: String, piece_id: String, xform: Transform3D) -> String:
	var def := Content.get_build_piece(piece_id)
	if def == null:
		return "Unknown piece"
	if not def.buildable:
		return "Can't be built"
	if not world.unlocks.is_build_piece_unlocked(player_key, piece_id):
		return "Blueprint not unlocked"
	if def.scene_path == "":
		return "Piece not available yet"
	var inv := world.inventory.get_player_inventory(player_key)
	if inv == null:
		return "No inventory"
	if config.require_build_tool and inv.count_of(config.build_tool_item) <= 0:
		return "Requires a builder tool"
	if not inv.has_items(def.cost):
		return "Not enough materials"
	var player := world.players.get_player_by_key(player_key)
	if player == null:
		return "No player"
	if not xform.origin.is_finite():
		return "Invalid position"
	var t := snap_transform(piece_id, xform)
	if player.global_position.distance_to(t.origin) > config.place_range:
		return "Too far away"
	if def.snap != BuildPieceDef.Snap.FREE and _slots.has(_slot_key(piece_id, t)):
		return "Already built here"
	if _overlaps(piece_id, t, config.player_mask):
		return "Blocked by a player"
	if def.snap == BuildPieceDef.Snap.FREE and _overlaps(piece_id, t, config.structure_mask):
		return "Blocked by a structure"
	return MachinePlacement.check(world, def, t)


func _overlaps(piece_id: String, t: Transform3D, mask: int) -> bool:
	if world == null or not world.is_inside_tree():
		return false
	var b := _get_bounds(piece_id)
	_query_shape.size = (b.size - Vector3.ONE * config.overlap_margin * 2.0).max(Vector3.ONE * 0.05)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _query_shape
	q.transform = Transform3D(t.basis, t * b.get_center())
	q.collision_mask = mask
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
			else:
				var merged := false
				for n: Node in inst.find_children("*", "CollisionShape3D", true, false):
					var cs := n as CollisionShape3D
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
	if server_place(piece_id, snapped, key) == 0:
		for item: Variant in def.cost:
			world.inventory.server_give(key, str(item), int(def.cost[item]))
		_reject(key, "Could not place")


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
	var key := sender_key()
	if key == "" or not _pieces.has(entity_id):
		return
	var player := world.players.get_player_by_key(key)
	var inv := world.inventory.get_player_inventory(key)
	if player == null or inv == null:
		return
	var def := Content.get_build_piece(str(_pieces[entity_id]["piece"]))
	if def != null and not def.buildable:
		_reject(key, "Part of the escape pod")
		return
	if config.require_build_tool and inv.count_of(config.build_tool_item) <= 0:
		_reject(key, "Requires a builder tool")
		return
	if player.global_position.distance_to(get_piece_transform(entity_id).origin) > config.deconstruct_range:
		_reject(key, "Too far away")
		return
	server_remove(entity_id, key)


## Server: remove a piece; refund to `refund_to_key` if not "".
func server_remove(entity_id: int, refund_to_key: String = "") -> void:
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
				var n := floori(float(def.cost[item]) * def.refund_ratio)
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
	node.call("set_open", not bool(node.get("is_open")))
	_cl_piece_state.rpc(entity_id, node.call("serialize_entity"))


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
	var xform := Codec.to_xform(data["xform"])
	root.name = "P%d" % id
	root.set_meta("entity_id", id)
	root.set_meta("piece_id", piece_id)
	root.transform = xform
	_register(id, piece_id, xform, str(data.get("owner", "")))
	root.tree_exited.connect(_unregister.bind(id))
	root.ready.connect(_on_piece_ready.bind(root, id, piece_id, data.get("state", {})), CONNECT_ONE_SHOT)
	return root


func _on_piece_ready(root: Node3D, id: int, piece_id: String, state: Dictionary) -> void:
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
	_pieces[id] = {"piece": piece_id, "xform": xform, "owner": owner_key}
	if piece_id == config.tether_piece_id or config.tether_anchor_pieces.has(piece_id):
		_tethers_dirty = true
	var def := Content.get_build_piece(piece_id)
	if def == null:
		return
	if def.snap == BuildPieceDef.Snap.GRID_FLOOR or def.snap == BuildPieceDef.Snap.GRID_WALL:
		_slots[_slot_key(piece_id, xform)] = id
	if config.foundation_pieces.has(piece_id):
		_foundations[id] = true
	if config.shelter_floor_pieces.has(piece_id) or config.shelter_roof_pieces.has(piece_id):
		var cell := _cell_of(xform.origin)
		var list: Array = _cells.get(cell, [])
		list.append(id)
		_cells[cell] = list


func _unregister(id: int) -> void:
	if not _pieces.has(id):
		return
	var e: Dictionary = _pieces[id]
	var xform: Transform3D = e["xform"]
	var key := _slot_key(e["piece"], xform)
	if _slots.get(key, 0) == id:
		_slots.erase(key)
	_foundations.erase(id)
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
func begin_placement(piece_id: String) -> void:
	cancel_placement()
	if not Content.has_build_piece(piece_id) or world == null or world.get_local_player() == null:
		return
	_placer = BuildPlacer.new()
	_placer.name = "BuildPlacer"
	_placer.setup(self, piece_id)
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
func aim_raycast(player: Player) -> Dictionary:
	var from := player.get_aim_origin()
	var q := PhysicsRayQueryParameters3D.create(from, from + player.get_aim_direction() * config.aim_range, config.aim_mask)
	q.exclude = [player.get_rid()]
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
	if is_placing() or world == null or not event.is_action_pressed("deconstruct"):
		return
	var player := world.get_local_player()
	if player == null or not player.is_local():
		return
	if config.require_build_tool and player.held_item_id != config.build_tool_item:
		return
	var id := get_aimed_piece_id(player)
	if id != 0:
		request_deconstruct(id)


func placement_summary() -> String:
	if _placer == null:
		return ""
	var def := Content.get_build_piece(_placer.piece_id)
	var inv := world.inventory.get_local_inventory()
	if def == null or inv == null:
		return ""
	var stock := PackedStringArray()
	for id: String in def.cost:
		stock.append("%s %d/%d" % [Content.item_name(id), inv.count_of(id), def.cost[id]])
	var state := _placer.reason()
	return def.display_name + "    " + ("   ".join(stock) if state in ["", "Not enough materials"] else state)
