class_name BuildPlacer
extends Node
## Client-side placement mode for the LOCAL player: translucent ghost that follows the aim, snaps via
## BuildService.snap_transform and is tinted by BuildService.check_place against the local mirrors.
##   LMB place (mode stays active) · R rotate · RMB / BuildService.cancel_placement() exit.
## Created by BuildService.begin_placement(); never instantiate directly.

var moving := 0
var piece_id: String = ""

var _service: BuildService
var _player: Player
var _ghost: Node3D
var _yaw: float = 0.0
## Cell where the player turned the ghost by hand: no automatic facing there.
var _turned_cell := Vector2i.MAX
var _snap_type: BuildPieceDef.Snap = BuildPieceDef.Snap.GRID_FLOOR
var _snapped: Transform3D = Transform3D.IDENTITY
var _valid: bool = false
var _reason: String = ""
var _painting := false
## Item that must stay in the hand while placing ("" = the builder tool's usual rules).
var _deploy_item := ""
var _last_cell := Vector3.INF
var _cooldown := 0.0
var _guide: MeshInstance3D
var _guide_ok: Mesh
var _guide_bad: Mesh
var _mat_ok: StandardMaterial3D
var _mat_bad: StandardMaterial3D


func setup(service: BuildService, p_piece_id: String) -> void:
	_service = service
	piece_id = p_piece_id


func _ready() -> void:
	_player = _service.world.get_local_player()
	if moving != 0:
		_yaw = BuildService._yaw_of(_service.get_piece_transform(moving))
	var def := Content.get_build_piece(piece_id)
	_deploy_item = def.deploy_item if def != null else ""
	_snap_type = def.snap if def != null else BuildPieceDef.Snap.GRID_FLOOR
	_mat_ok = _ghost_material(_service.config.ghost_ok_color)
	_mat_bad = _ghost_material(_service.config.ghost_bad_color)
	_ghost = _make_ghost(def)
	_ghost.visible = false
	add_child(_ghost)
	preview_model(_ghost, def)
	_install_guides(_service._get_bounds(piece_id))
	_strip_collision(_ghost)  # after _ready: pieces build their colliders there


func _exit_tree() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()


func reason() -> String:
	return _reason


func _process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_service.cancel_placement()
		return
	if _deploy_item != "" and _player.held_item_id != _deploy_item:
		_service.cancel_placement()
		return
	if _player.input_locked:
		_painting = false
		_ghost.visible = false
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	var cfg := _service.config
	var hit := _service.aim_raycast(_player, moving)
	var pos: Vector3
	if hit.is_empty():
		var end := _player.get_aim_origin() + _player.get_aim_direction() * cfg.aim_range
		pos = Vector3(end.x, _service.world.get_height(end.x, end.z), end.z)
	else:
		pos = hit["position"]
	if _snap_type == BuildPieceDef.Snap.FREE and Input.is_key_pressed(KEY_SHIFT):
		pos.x = snappedf(pos.x, 0.25)
		pos.z = snappedf(pos.z, 0.25)
	elif _snap_type == BuildPieceDef.Snap.GRID_FLOOR and hit.get("collider") is StructurePiece:
		var tile := hit["collider"] as StructurePiece
		if tile.kind in StructurePiece.TILE_KINDS:
			pos = extend_half(pos, tile.global_transform, cfg.grid_size) if tile.angled \
				else extend_edge(pos, tile.global_position, cfg.grid_size)
	var yaw := _yaw if _service._cell_of(pos) == _turned_cell else _service.suggest_yaw(piece_id, pos, _yaw)
	_snapped = _service.snap_transform(piece_id, Transform3D(Basis(Vector3.UP, yaw), pos))
	var reason := _service.check_place(_player.player_key, piece_id, _snapped, moving)
	var valid := reason == ""
	if valid != _valid or reason != _reason:
		_valid = valid
		_reason = reason
		_service.placement_validity_changed.emit(valid, reason)
	_ghost.global_transform = _snapped
	if not _ghost.visible or _ghost.get_meta("valid", false) != valid:
		_set_material(_mat_ok if valid else _mat_bad)
		_ghost.set_meta("valid", valid)
	_ghost.visible = true
	if _painting and not Input.is_action_pressed("primary"):
		_painting = false
	if _painting and valid and _cooldown <= 0.0 and not _snapped.origin.is_equal_approx(_last_cell):
		_place()


## The outer fifth of a tile targets its neighbour. The centre remains available for stacking.
static func extend_edge(pos: Vector3, center: Vector3, size: float) -> Vector3:
	var d := pos - center
	if maxf(absf(d.x), absf(d.z)) < size * 0.30:
		return pos
	var axis := Vector3.RIGHT * signf(d.x) if absf(d.x) > absf(d.z) else Vector3.BACK * signf(d.z)
	return center + axis * size


## Same for a triangular tile: its short sides reach the neighbours, its long side the other half of the cell.
static func extend_half(pos: Vector3, tile: Transform3D, size: float) -> Vector3:
	var local := tile.affine_inverse() * pos
	if local.x + local.z > -size * 0.2 or minf(local.x, local.z) > -size * 0.30:
		return pos
	var axis := Vector3.LEFT if local.x < local.z else Vector3.FORWARD
	return tile.origin + tile.basis * axis * size


func stop_painting() -> void:
	_painting = false


func _place() -> void:
	_last_cell = _snapped.origin
	_cooldown = 0.24
	if moving != 0:
		_service.request_move(moving, _snapped)
	else:
		_service.request_place(piece_id, _snapped)


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(_player) or _player.input_locked:
		return
	if event.is_action_pressed("primary"):
		get_viewport().set_input_as_handled()
		if _valid:
			_painting = _snap_type != BuildPieceDef.Snap.FREE
			_place()
		elif _reason != "":
			_service.world.request_ui("message", {"text": _reason})
	elif event.is_action_pressed("rotate_piece"):
		get_viewport().set_input_as_handled()
		var step := _service.config.free_rotate_step_deg if _snap_type == BuildPieceDef.Snap.FREE \
			else _service.config.grid_rotate_step_deg
		if Input.is_key_pressed(KEY_SHIFT):
			step = -step
		if _service.config.half_tile_pieces.has(piece_id):
			_yaw = BuildService._yaw_of(_snapped)
			_turned_cell = _service._cell_of(_snapped.origin)
		_yaw = wrapf(_yaw + deg_to_rad(step), 0.0, TAU)
	elif event.is_action_pressed("secondary"):
		get_viewport().set_input_as_handled()
		_service.cancel_placement()


func is_valid_placement() -> bool:
	return _valid


func get_snapped_transform() -> Transform3D:
	return _snapped


func _make_ghost(def: BuildPieceDef) -> Node3D:
	var root: Node3D = null
	if def != null and def.scene_path != "":
		var scene := load(def.scene_path) as PackedScene
		if scene != null:
			root = scene.instantiate() as Node3D
	if root == null:
		root = Node3D.new()
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = _service.config.default_free_bounds
		mi.mesh = box
		mi.position.y = box.size.y / 2.0
		root.add_child(mi)
	root.process_mode = Node.PROCESS_MODE_DISABLED
	root.top_level = true
	return root


func _strip_collision(n: Node) -> void:
	if n is CollisionObject3D:
		(n as CollisionObject3D).collision_layer = 0
		(n as CollisionObject3D).collision_mask = 0
	elif n is CollisionShape3D:
		(n as CollisionShape3D).disabled = true
	for c: Node in n.get_children():
		if c is Interactable:
			c.queue_free()
		else:
			_strip_collision(c)


## Bake solid brackets and socket diamonds in local space once per selection.
## Only swap the mesh on a validity change. The guide follows the ghost transform.
func _install_guides(bounds: AABB) -> void:
	_guide = MeshInstance3D.new()
	_guide.name = "SnapGuide"
	_guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var half_tile := _service.config.half_tile_pieces.has(piece_id)
	_guide_ok = guide_mesh(bounds, _snap_type, true, half_tile)
	_guide_bad = guide_mesh(bounds, _snap_type, false, half_tile)
	_ghost.add_child(_guide)


static func guide_mesh(bounds: AABB, snap: BuildPieceDef.Snap, valid: bool, half_tile: bool = false) -> Mesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var finish := StandardMaterial3D.new()
	finish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	finish.albedo_color = Color("aaffec") if valid else Color("ff8161")
	tool.set_material(finish)
	if half_tile:
		_half_guide(tool, bounds.size.x, valid)
		tool.index()
		return tool.commit()
	var wall := snap == BuildPieceDef.Snap.GRID_WALL
	var half := bounds.size * 0.5
	var center := bounds.get_center()
	center.y = 0.055
	half.x += 0.04
	half.z += 0.04
	var arm := clampf(half.x * 0.25, 0.12, 0.44)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var point := center + Vector3(x * half.x, 0, z * half.z)
			_mark(tool, point - Vector3.RIGHT * x * arm * 0.5, Vector3(arm, 0.045, 0.045))
			if wall:
				_mark(tool, point + Vector3.UP * arm * 0.5, Vector3(0.045, arm, 0.045))
			else:
				_mark(tool, point - Vector3.BACK * z * arm * 0.5, Vector3(0.045, 0.045, arm))
		if snap == BuildPieceDef.Snap.GRID_FLOOR or wall:
			_mark(tool, center + Vector3.RIGHT * x * half.x, Vector3(0.16, 0.06, 0.16), PI / 4.0)
			if not wall:
				_mark(tool, center + Vector3.BACK * x * half.z, Vector3(0.16, 0.06, 0.16), PI / 4.0)
	var front := center + Vector3.BACK * (half.z + 0.19)
	for side: float in [-1.0, 1.0]:
		var shift := side * 0.09 if valid else 0.0
		_mark(tool, front + Vector3.RIGHT * shift, Vector3(0.3, 0.05, 0.05), side * PI / 4.0)
	tool.index()
	return tool.commit()


## Brackets on the three corners of a triangular tile, diamonds on its sides, chevrons (or a blocked
## X) in front of the long side.
static func _half_guide(tool: SurfaceTool, size: float, valid: bool) -> void:
	var corners := StructurePiece.half_tile_corners(size, -0.04)
	for i in 3:
		var a := Vector3(corners[i].x, 0.055, corners[i].y)
		for other: int in [(i + 1) % 3, (i + 2) % 3]:
			var b := Vector3(corners[other].x, 0.055, corners[other].y)
			var way := (b - a).normalized()
			var yaw := atan2(-way.z, way.x)
			_mark(tool, a + way * 0.22, Vector3(0.44, 0.045, 0.045), yaw)
			if other == (i + 1) % 3:
				_mark(tool, (a + b) * 0.5, Vector3(0.16, 0.06, 0.16), yaw + PI / 4.0)
	var out := Vector3(1, 0, 1).normalized()
	for side: float in [-1.0, 1.0]:
		var shift := Vector3(1, 0, -1).normalized() * side * (0.09 if valid else 0.0)
		_mark(tool, Vector3.UP * 0.055 + out * 0.26 + shift, Vector3(0.3, 0.05, 0.05), PI / 4.0 + side * PI / 4.0)


static func _mark(tool: SurfaceTool, center: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var block := BoxMesh.new()
	block.size = size
	tool.append_from(block, 0, Transform3D(Basis(Vector3.UP, yaw), center))


func _set_material(mat: Material) -> void:
	for n: Node in _ghost.find_children("*", "GeometryInstance3D", true, false):
		if n == _guide:
			_guide.mesh = _guide_ok if mat == _mat_ok else _guide_bad
			continue
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(n as GeometryInstance3D).material_override = mat


func _ghost_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


## These machines normally create their meshes only after being registered with the power grid.
static func preview_model(root: Node3D, def: BuildPieceDef) -> void:
	if root is FarmMachine:
		var farm := root as FarmMachine
		farm.machine_def = Content.get_machine(def.machine_id)
		farm._visual_root = Node3D.new()
		farm.add_child(farm._visual_root)
		farm._build_visuals()
	elif root is GrowLightMachine:
		(root as GrowLightMachine)._build_visuals()
