class_name ViewmodelArm
extends Node3D
## One first-person gloved arm (assets/models/player/fp_arms.glb, tools/blender/fp_arms.py). This node
## is the fist's grip frame: the handle runs along local Y through the origin, the forearm goes back
## along +Z. Fingers close round the handle by turning their bones about Y (`set_curl`), the forearm
## bends at the wrist without moving the fist (`set_wrist_bend`), and `get_grip()` is where the held
## item hangs. The cuff band takes the suit accent colour.

const SIDE_RIGHT := "R"
const SIDE_LEFT := "L"
const ACCENT_MATERIAL := "Accent"
const FOREARM := "Forearm"
const HAND := "Hand"
const FINGERS: PackedStringArray = ["Index", "Middle", "Ring", "Pinky"]
const FINGER_JOINTS := 3
const THUMB := "Thumb"
const THUMB_JOINTS := 2
## Share of the finger curl the thumb gets (it wraps the other way round the handle).
const THUMB_CURL_SHARE := 0.6

var side: String = SIDE_RIGHT
var _index_extension := 0.0
var curl: float = 0.0
var _skeleton: Skeleton3D
var _grip: Node3D
## bone index -> [rest rotation (Quaternion), rest global basis, wrap sign]
var _fingers: Dictionary = {}
var _seal: MeshInstance3D
static var _weave: ImageTexture
var _forearm: int = -1
var _hand: int = -1
var _accent_materials: Array[BaseMaterial3D] = []


## Loads both arms from the model; returns [right, left] (empty if the model is missing).
static func load_pair(model_path: String) -> Array[ViewmodelArm]:
	var out: Array[ViewmodelArm] = []
	var scene := load(model_path) as PackedScene if ResourceLoader.exists(model_path) else null
	if scene == null:
		return out
	var root := scene.instantiate()
	for s: String in [SIDE_RIGHT, SIDE_LEFT]:
		for sk: Node in root.find_children("*", "Skeleton3D", true, false):
			var skeleton := sk as Skeleton3D
			if skeleton.find_bone("%s_%s" % [HAND, s]) >= 0:
				var arm := ViewmodelArm.new()
				arm.name = "Arm" + s
				arm._adopt(skeleton, s)
				out.append(arm)
				break
	root.free()
	return out


func _adopt(skeleton: Skeleton3D, p_side: String) -> void:
	side = p_side
	_skeleton = skeleton
	skeleton.get_parent().remove_child(skeleton)
	skeleton.owner = null
	for n: Node in skeleton.find_children("*", "", true, false):
		n.owner = null
	skeleton.transform = Transform3D.IDENTITY
	add_child(skeleton)
	_grip = Node3D.new()
	_grip.name = "Grip"
	add_child(_grip)
	_forearm = skeleton.find_bone("%s_%s" % [FOREARM, side])
	_hand = skeleton.find_bone("%s_%s" % [HAND, side])
	_add_seal()
	var mirror := 1.0 if side == SIDE_RIGHT else -1.0
	for f: String in FINGERS:
		for j in FINGER_JOINTS:
			_add_finger("%s%d_%s" % [f, j + 1, side], mirror)
	for j in THUMB_JOINTS:
		_add_finger("%s%d_%s" % [THUMB, j + 1, side], -mirror * THUMB_CURL_SHARE)
	for mi: Node in skeleton.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add_finger(bone_name: String, wrap: float) -> void:
	var i := _skeleton.find_bone(bone_name)
	if i < 0:
		return
	_fingers[i] = [_skeleton.get_bone_rest(i).basis.get_rotation_quaternion(),
		_skeleton.get_bone_global_rest(i).basis.orthonormalized(), wrap, bone_name.begins_with("Index")]


func get_skeleton() -> Skeleton3D:
	return _skeleton


## Where the held item attaches (the middle of the fist).
func get_grip() -> Node3D:
	return _grip


func get_finger_bone_count() -> int:
	return _fingers.size()


## Closes (+) or opens (-) every finger by `radians` per joint from the modelled fist.
func set_curl(radians: float, index_extension := 0.0) -> void:
	if is_equal_approx(curl,radians) and is_equal_approx(_index_extension,index_extension):
		return
	_index_extension = index_extension
	curl = radians
	for i: int in _fingers:
		var data: Array = _fingers[i]
		var g: Basis = data[1]
		var bend := radians - (index_extension if data[3] else 0.0)
		var turn := Basis(Vector3.UP, bend * float(data[2]))
		_skeleton.set_bone_pose_rotation(i, (data[0] as Quaternion) * Quaternion(g.inverse() * turn * g))


## Bends the wrist so the forearm points along `dir` (this node's space; from the wrist toward the
## elbow), turning at most `max_bend` radians from straight. Returns the bend applied.
func aim_forearm(dir: Vector3, max_bend: float) -> float:
	var rest := Vector3.BACK
	var d := dir.normalized()
	if d.length_squared() < 0.5:
		set_wrist_bend(Basis.IDENTITY)
		return 0.0
	var axis := rest.cross(d)
	var angle := rest.angle_to(d)
	if axis.length_squared() < 0.000001:
		set_wrist_bend(Basis.IDENTITY)
		return 0.0
	angle = minf(angle, max_bend)
	set_wrist_bend(Basis(axis.normalized(), angle))
	return angle


## Turns the forearm about the wrist by `turn` (this node's axes); the hand and item don't move.
func set_wrist_bend(turn: Basis) -> void:
	if _forearm < 0 or _hand < 0:
		return
	var f_rest := _skeleton.get_bone_global_rest(_forearm)
	var h_rest := _skeleton.get_bone_global_rest(_hand)
	var wrist := h_rest.origin
	if _seal != null:
		# The sealing boot straddles the two rigid ends even at maximum deflection.
		_seal.basis = Basis(Quaternion.IDENTITY.slerp(turn.get_rotation_quaternion(), 0.5))
		_seal.position = wrist + _seal.basis.z * 0.006
	var fg := f_rest.basis.orthonormalized()
	var hg := h_rest.basis.orthonormalized()
	_skeleton.set_bone_pose_rotation(_forearm,
		_skeleton.get_bone_rest(_forearm).basis.get_rotation_quaternion() * Quaternion(fg.inverse() * turn * fg))
	_skeleton.set_bone_pose_position(_forearm, wrist + turn * (f_rest.origin - wrist))
	_skeleton.set_bone_pose_rotation(_hand,
		_skeleton.get_bone_rest(_hand).basis.get_rotation_quaternion() * Quaternion(hg.inverse() * turn.inverse() * hg))


## The wrist joint in this node's space.
func get_wrist_position() -> Vector3:
	return _skeleton.get_bone_global_pose(_hand).origin if _hand >= 0 else Vector3.ZERO


## The elbow end of the forearm in this node's space (follows the wrist bend).
func get_elbow_position() -> Vector3:
	return _skeleton.get_bone_global_pose(_forearm).origin if _forearm >= 0 else Vector3.ZERO


## Rounded pressure joint. Ribbing follows the bend bisector, rather than either bone.
func _add_seal() -> void:
	if _hand < 0:
		return
	_seal = MeshInstance3D.new()
	_seal.name = "WristSeal"
	var ball := SphereMesh.new()
	ball.radius = 0.044
	ball.height = 0.09
	ball.radial_segments = 12
	ball.rings = 8
	var arrays := ball.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors := PackedColorArray()
	var rotation_x := Basis(Vector3.RIGHT, PI * 0.5)
	for i in v.size():
		var ridge := (i / 13) % 2 == 0
		v[i] = rotation_x * v[i] * (1.0 if ridge else 0.986)
		n[i] = rotation_x * n[i]
		colors.append(Color(0.29, 0.35, 0.4) if ridge else Color(0.10, 0.13, 0.18))
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.76
	_seal.mesh = mesh
	_seal.material_override = m
	_seal.position = _skeleton.get_bone_global_rest(_hand).origin
	add_child(_seal)


## Seamless twill pattern shared by both suit sleeves and the glove panels.
static func _cloth() -> Texture2D:
	if _weave == null:
		var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
		for y in 64:
			for x in 64:
				var thread := (x / 4 + y / 4) % 4 < 2
				var across := (x if thread else y) % 4
				var along := (y if thread else x) % 4
				var tone := (0.79 if across == 0 else 0.98) - (0.05 if along == 0 else 0.0)
				img.set_pixel(x, y, Color(tone, tone, tone))
		img.generate_mipmaps()
		_weave = ImageTexture.create_from_image(img)
	return _weave


## Duplicates every material under `root` with the viewmodel FOV and depth squash (so the hands and
## the held item draw at their own FOV and never clip into walls), no shadows cast. Accent materials
## (the cuff band) are remembered for `set_accent`.
static func prepare_materials(root: Node, fov: float, z_clip_scale: float, accents: Array[BaseMaterial3D] = []) -> void:
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.material_override is BaseMaterial3D:
			mi.material_override = _viewmodel_material(mi.material_override as BaseMaterial3D, fov, z_clip_scale, accents)
			continue
		if mi.mesh == null:
			continue
		# Own copy of the mesh with the viewmodel materials on it (cheap: the vertex data is shared
		# copy-on-write). Surface overrides on a mesh that has its own materials would do the same, but
		# the headless renderer reports errors freeing those.
		var mesh := mi.mesh.duplicate() as Mesh
		var array_mesh := mesh as ArrayMesh
		for s in mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m == null:
				continue
			var vm_mat := _viewmodel_material(m, fov, z_clip_scale, accents)
			if array_mesh != null and mi.get_surface_override_material(s) == null:
				array_mesh.surface_set_material(s, vm_mat)
			else:
				mi.set_surface_override_material(s, vm_mat)
		mi.mesh = mesh


static func _viewmodel_material(src: BaseMaterial3D, fov: float, z_clip_scale: float,
		accents: Array[BaseMaterial3D]) -> BaseMaterial3D:
	var m := src.duplicate() as BaseMaterial3D
	m.use_fov_override = true
	m.fov_override = fov
	m.use_z_clip_scale = true
	m.z_clip_scale = z_clip_scale
	if src.resource_name == "Glove":
		m.albedo_color = Color("c3cbd0")
		m.albedo_texture = _cloth()
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 19.0
		m.roughness = 0.87
	elif src.resource_name == "Joint":
		m.albedo_color = Color("253644")
		m.metallic = 0.58
		m.roughness = 0.34
	if src.resource_name == ACCENT_MATERIAL:
		accents.append(m)
	return m


func prepare(fov: float, z_clip_scale: float) -> void:
	_accent_materials.clear()
	prepare_materials(self, fov, z_clip_scale, _accent_materials)


func set_accent(color: Color) -> void:
	for m: BaseMaterial3D in _accent_materials:
		m.albedo_color = color


func get_accent() -> Color:
	return _accent_materials[0].albedo_color if not _accent_materials.is_empty() else Color.BLACK


static func clear_cache() -> void:
	_weave = null
