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
	_strip_collision(_ghost)  # after _ready: pieces build their colliders there


func _exit_tree() -> void:
	if is_instance_valid(_ghost):
		_ghost.queue_free()


func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_service.cancel_placement()
		return
	var cfg := _service.config
	var hit := _service.aim_raycast(_player)
	var pos: Vector3
	if hit.is_empty():
		var end := _player.get_aim_origin() + _player.get_aim_direction() * cfg.aim_range
		pos = Vector3(end.x, _service.world.get_height(end.x, end.z), end.z)
	else:
		pos = hit["position"]
	_snapped = _service.snap_transform(piece_id, Transform3D(Basis(Vector3.UP, _yaw), pos))
	var reason := _service.check_place(_player.player_key, piece_id, _snapped)
	var valid := reason == ""
	if valid != _valid or reason != _reason:
		_valid = valid
		_reason = reason
		_service.placement_validity_changed.emit(valid, reason)
	_ghost.global_transform = _snapped
	_ghost.visible = true
	_set_material(_mat_ok if valid else _mat_bad)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("primary"):
		get_viewport().set_input_as_handled()
		if _valid:
			_service.request_place(piece_id, _snapped)
		elif _reason != "":
			_service.world.request_ui("message", {"text": _reason})
	elif event.is_action_pressed("rotate_piece"):
		get_viewport().set_input_as_handled()
		var step := _service.config.free_rotate_step_deg if _snap_type == BuildPieceDef.Snap.FREE \
			else _service.config.grid_rotate_step_deg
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
		(n as GeometryInstance3D).material_override = mat


func _ghost_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m
