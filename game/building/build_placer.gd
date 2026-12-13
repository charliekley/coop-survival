class_name BuildPlacer
extends Node
## Client-side placement mode for the LOCAL player: translucent ghost that follows the aim, snaps via
## BuildService.snap_transform and is tinted by BuildService.check_place against the local mirrors.
##   LMB place (mode stays active) · R rotate · RMB / BuildService.cancel_placement() exit.
## Created by BuildService.begin_placement(); never instantiate directly.

var piece_id: String = ""

var _service: BuildService
var _player: Player
var _ghost: Node3D
var _yaw: float = 0.0
var _snap_type: BuildPieceDef.Snap = BuildPieceDef.Snap.GRID_FLOOR
var _snapped: Transform3D = Transform3D.IDENTITY
var _valid: bool = false
var _reason: String = ""
var _painting := false
var _last_cell := Vector3.INF
var _cooldown := 0.0
var _mat_ok: StandardMaterial3D
var _mat_bad: StandardMaterial3D


func setup(service: BuildService, p_piece_id: String) -> void:
	_service = service
	piece_id = p_piece_id


func _ready() -> void:
	_player = _service.world.get_local_player()
	var def := Content.get_build_piece(piece_id)
	_snap_type = def.snap if def != null else BuildPieceDef.Snap.GRID_FLOOR
	_mat_ok = _ghost_material(_service.config.ghost_ok_color)
	_mat_bad = _ghost_material(_service.config.ghost_bad_color)
	_ghost = _make_ghost(def)
	_ghost.visible = false
	add_child(_ghost)
	preview_model(_ghost, def)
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
	if _player.input_locked:
		_painting = false
		_ghost.visible = false
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	var cfg := _service.config
	var hit := _service.aim_raycast(_player)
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
		if tile.kind in [StructurePiece.Kind.FOUNDATION, StructurePiece.Kind.FLOOR, StructurePiece.Kind.ROOF]:
			pos = extend_edge(pos, tile.global_position, cfg.grid_size)
	_snapped = _service.snap_transform(piece_id, Transform3D(Basis(Vector3.UP, _yaw), pos))
	var reason := _service.check_place(_player.player_key, piece_id, _snapped)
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


func _place() -> void:
	_last_cell = _snapped.origin
	_cooldown = 0.24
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


func _set_material(mat: Material) -> void:
	for n: Node in _ghost.find_children("*", "GeometryInstance3D", true, false):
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
