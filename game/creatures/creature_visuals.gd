class_name CreatureVisuals
extends RefCounted
## Creature visuals + animation. Pure presentation (clients and host).
## Forward is -Z. The node origin is the creature's body center.
## Stalkers use the skinned model (generated mesh, rigged by tools/blender/stalker_rig.py) when it
## exists; everything else, and the stalker without its model, uses procedural placeholder shapes.

const DRIFTER_BODY := Color(0.25, 0.85, 0.8, 0.55)
const DRIFTER_GLOW := Color(0.3, 1.0, 0.9)
const DRIFTER_RIBBON := Color(0.35, 0.95, 0.85, 0.5)
const STALKER_BODY := Color(0.17, 0.08, 0.27)
const STALKER_EYE := Color(1.0, 0.65, 0.1)
const GUARDIAN_BODY := Color(0.45, 0.22, 0.12)
const GUARDIAN_EYE := Color(0.3, 1.0, 0.5)
## Guardians (wreck crawlers) are squat, smaller stalker-likes.
const GUARDIAN_SCALE := Vector3(1.0, 0.65, 0.75)
const FLASH_COLOR := Color(1.0, 0.25, 0.2)

const DRIFTER_BODY_RADIUS: float = 0.5
const DRIFTER_BODY_SQUASH: float = 0.85
const DRIFTER_TENTACLES: int = 6
const DRIFTER_TENTACLE_RING: float = 0.28
const DRIFTER_RIBBON_LEN: float = 0.9
const DRIFTER_BOB_AMP: float = 0.08
const DRIFTER_BOB_SPEED: float = 1.6
const DRIFTER_SWAY_SPEED: float = 2.2
const DRIFTER_SWAY_AMP: float = 0.35
const DRIFTER_NIGHT_GLOW: float = 1.6
const DRIFTER_DAY_GLOW: float = 0.25

const STALKER_LEG_PAIRS: int = 3
const STALKER_LEG_SPACING: float = 0.55
const STALKER_LEG_SPEED: float = 7.0
const STALKER_RUN_MULT: float = 1.8
const STALKER_LEG_AMP: float = 0.7
const STALKER_EYE_ENERGY: float = 3.0

## Modelled stalker: a Skeleton3D with bones Spine0..2, Neck, Head, Tail0..N and per leg
## Leg<i>_Upper / Leg<i>_Lower, animated procedurally. Its material's emission texture is the spine glow.
const STALKER_MODEL := "res://assets/models/creatures/stalker.glb"
const STALKER_LEG_SWING: float = 0.32
const STALKER_KNEE_LIFT: float = 0.45
const STALKER_TAIL_SWAY: float = 0.12
const STALKER_TAIL_SPEED: float = 1.7
const STALKER_TAIL_LAG: float = 0.7
const STALKER_HEAD_LUNGE: float = 0.35
const STALKER_HEAD_SPEED: float = 10.0
const STALKER_HEAD_SWAY: float = 0.08
const STALKER_BREATH: float = 0.025
const STALKER_BREATH_SPEED: float = 1.4
const STALKER_GLOW_DAY: float = 0.6
const STALKER_GLOW_NIGHT: float = 4.0

const FLASH_ENERGY: float = 2.0
const DEATH_TILT: float = 1.4

var root: Node3D
var _legs: Array[Node3D] = []
var _tentacles: Array[Node3D] = []
var _body_mats: Array[StandardMaterial3D] = []
var _glow_mat: StandardMaterial3D
var _is_drifter: bool = false
var _base_y: float = 0.0
var _phase_seed: float = 0.0
var _scale: Vector3 = Vector3.ONE
var _skel: Skeleton3D
## Per animated bone: {bone, rest (Quaternion), axis (Vector3, bone-local), phase, ...}
var _leg_bones: Array[Dictionary] = []
var _tail_bones: Array[Dictionary] = []
var _head_bone: Dictionary = {}
var _breath_bone: Dictionary = {}
var _head_angle: float = 0.0
var _glow_mats: Array[StandardMaterial3D] = []


func build(behaviour: String, phase_seed: float) -> Node3D:
	_phase_seed = phase_seed
	root = Node3D.new()
	root.name = "Visual"
	_is_drifter = behaviour == "passive_grazer"
	if _is_drifter:
		_build_drifter()
	elif behaviour == "guardian":
		_build_stalker(GUARDIAN_BODY, GUARDIAN_EYE)
		_scale = GUARDIAN_SCALE
		root.scale = _scale
	elif not _build_stalker_model():
		_build_stalker(STALKER_BODY, STALKER_EYE)
	return root


func has_model() -> bool:
	return _skel != null


## Loads the rigged stalker. Materials are duplicated per creature so hit flashes stay local.
func _build_stalker_model() -> bool:
	if not ResourceLoader.exists(STALKER_MODEL):
		return false
	var scene := load(STALKER_MODEL) as PackedScene
	if scene == null:
		return false
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)
	_skel = model.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	if _skel == null:
		model.free()
		return false
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as StandardMaterial3D
			mi.set_surface_override_material(i, m)
			m.emission_enabled = true
			m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
			m.emission = Color.BLACK
			_glow_mats.append(m)
	_setup_bones()
	return true


func _bone_entry(name: String, model_axis: Vector3, phase: float = 0.0) -> Dictionary:
	var b := _skel.find_bone(name)
	if b < 0:
		return {}
	var global_rest := _skel.get_bone_global_rest(b)
	return {
		"bone": b,
		"rest": _skel.get_bone_rest(b).basis.get_rotation_quaternion(),
		"axis": (global_rest.basis.inverse() * model_axis).normalized(),
		"phase": phase,
	}


## Finds the legs (tripod gait: alternate legs on each side, opposite on the other), tail and head.
func _setup_bones() -> void:
	var legs: Array[Dictionary] = []
	var i := 0
	while _skel.find_bone("Leg%d_Upper" % i) >= 0:
		var lower := _skel.find_bone("Leg%d_Lower" % i)
		var foot := _skel.get_bone_global_rest(lower).origin
		legs.append({"i": i, "side": 1 if foot.x > 0.0 else 0, "z": foot.z})
		i += 1
	for side in [0, 1]:
		var on_side := legs.filter(func(l: Dictionary) -> bool: return l["side"] == side)
		on_side.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["z"] < b["z"])
		for rank in on_side.size():
			var n: int = on_side[rank]["i"]
			var phase := PI * float((rank + side) % 2)
			var entry := _bone_entry("Leg%d_Upper" % n, Vector3.RIGHT, phase)
			entry["lower"] = _bone_entry("Leg%d_Lower" % n, Vector3.RIGHT, phase)
			_leg_bones.append(entry)
	var k := 0
	while _skel.find_bone("Tail%d" % k) >= 0:
		_tail_bones.append(_bone_entry("Tail%d" % k, Vector3.UP, -float(k) * STALKER_TAIL_LAG))
		k += 1
	_head_bone = _bone_entry("Head", Vector3.RIGHT)
	_breath_bone = _bone_entry("Spine1", Vector3.RIGHT)


func _pose(entry: Dictionary, angle: float) -> void:
	if entry.is_empty():
		return
	var rest: Quaternion = entry["rest"]
	_skel.set_bone_pose_rotation(entry["bone"], rest * Quaternion(entry["axis"], angle))


func _animate_model(t: float, anim: int, night: float, flash: float, moving: bool) -> void:
	var speed := STALKER_LEG_SPEED * (STALKER_RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0)
	var gait := 1.0 if moving else 0.0
	for leg in _leg_bones:
		var ph := t * speed + float(leg["phase"])
		_pose(leg, sin(ph) * STALKER_LEG_SWING * gait)
		# The knee bends while the foot swings forward, so it lifts instead of dragging.
		_pose(leg["lower"], -maxf(0.0, cos(ph)) * STALKER_KNEE_LIFT * gait)
	var sway := STALKER_TAIL_SWAY * (1.6 if moving else 1.0)
	for tb in _tail_bones:
		_pose(tb, sin(t * STALKER_TAIL_SPEED + _phase_seed + float(tb["phase"])) * sway)
	var lunge := STALKER_HEAD_LUNGE if anim == CreatureAI.Anim.ATTACK else 0.0
	_head_angle = move_toward(_head_angle, lunge, STALKER_HEAD_SPEED * 0.016)
	_pose(_head_bone, _head_angle + sin(t * 0.9 + _phase_seed) * STALKER_HEAD_SWAY)
	_pose(_breath_bone, sin(t * STALKER_BREATH_SPEED + _phase_seed) * STALKER_BREATH)
	var glow := lerpf(STALKER_GLOW_DAY, STALKER_GLOW_NIGHT, night)
	for m in _glow_mats:
		m.emission_energy_multiplier = glow
		# Emission (ADD) = (colour + glow texture) x energy: the hit flash rides on the colour.
		m.emission = FLASH_COLOR * (flash * FLASH_ENERGY / glow)


## Current animated angle of the head bone (tests).
func get_head_angle() -> float:
	return _head_angle


## Rotation of a skeleton bone away from its rest pose, in radians (tests).
func get_bone_offset(bone_name: String) -> float:
	if _skel == null:
		return 0.0
	var b := _skel.find_bone(bone_name)
	var rest := _skel.get_bone_rest(b).basis.get_rotation_quaternion()
	return rest.angle_to(_skel.get_bone_pose_rotation(b))


func _mat(color: Color, emissive: bool = false, energy: float = 1.0, alpha: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
	return m


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_drifter() -> void:
	var body_mat := _mat(DRIFTER_BODY, true, DRIFTER_DAY_GLOW, true)
	body_mat.emission = DRIFTER_GLOW
	_glow_mat = body_mat
	_body_mats.append(body_mat)
	var sphere := SphereMesh.new()
	sphere.radius = DRIFTER_BODY_RADIUS
	sphere.height = DRIFTER_BODY_RADIUS * 2.0
	var body := _mesh(root, sphere, body_mat)
	body.scale = Vector3(1.0, DRIFTER_BODY_SQUASH, 1.0)
	for i in DRIFTER_TENTACLES:
		var a := TAU * float(i) / float(DRIFTER_TENTACLES)
		var pivot := Node3D.new()
		pivot.position = Vector3(cos(a) * DRIFTER_TENTACLE_RING, -DRIFTER_BODY_RADIUS * 0.6, sin(a) * DRIFTER_TENTACLE_RING)
		root.add_child(pivot)
		var ribbon_mat := _mat(DRIFTER_RIBBON, true, DRIFTER_DAY_GLOW, true)
		_body_mats.append(ribbon_mat)
		var box := BoxMesh.new()
		box.size = Vector3(0.08, DRIFTER_RIBBON_LEN, 0.015)
		_mesh(pivot, box, ribbon_mat, Vector3(0, -DRIFTER_RIBBON_LEN * 0.5, 0))
		var tip := Node3D.new()
		tip.position = Vector3(0, -DRIFTER_RIBBON_LEN, 0)
		pivot.add_child(tip)
		var tip_box := BoxMesh.new()
		tip_box.size = Vector3(0.06, DRIFTER_RIBBON_LEN * 0.6, 0.012)
		_mesh(tip, tip_box, ribbon_mat, Vector3(0, -DRIFTER_RIBBON_LEN * 0.3, 0))
		pivot.set_meta("phase", a + _phase_seed)
		_tentacles.append(pivot)


func _build_stalker(body_color: Color, eye_color: Color) -> void:
	var body_mat := _mat(body_color)
	_body_mats.append(body_mat)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.32
	capsule.height = 1.6
	var body := _mesh(root, capsule, body_mat, Vector3(0, 0.25, 0))
	body.rotation.x = PI * 0.5
	var head_sphere := SphereMesh.new()
	head_sphere.radius = 0.22
	head_sphere.height = 0.44
	_mesh(root, head_sphere, body_mat, Vector3(0, 0.32, -0.85))
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.06
	eye_mesh.height = 0.12
	for side in [-1.0, 1.0]:
		var eye_mat := _mat(eye_color, true, STALKER_EYE_ENERGY)
		_mesh(root, eye_mesh, eye_mat, Vector3(side * 0.11, 0.38, -1.03))
	var leg_mesh := CapsuleMesh.new()
	leg_mesh.radius = 0.05
	leg_mesh.height = 0.7
	var leg_mat := _mat(body_color.lightened(0.08))
	_body_mats.append(leg_mat)
	for pair in STALKER_LEG_PAIRS:
		for side in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(side * 0.3, 0.1, (float(pair) - 1.0) * STALKER_LEG_SPACING)
			root.add_child(pivot)
			var leg := _mesh(pivot, leg_mesh, leg_mat, Vector3(side * 0.12, -0.3, 0))
			leg.rotation.z = side * 0.35
			pivot.set_meta("phase", PI * float((pair + (1 if side > 0.0 else 0)) % 2))
			_legs.append(pivot)


## t: seconds; anim: CreatureAI.Anim; night: 0..1; flash: 0..1 hit flash; death: 0..1 death progress.
func animate(t: float, anim: int, night: float, flash: float, death: float) -> void:
	if root == null:
		return
	var moving := anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN
	if _is_drifter:
		var bob := sin(t * DRIFTER_BOB_SPEED + _phase_seed) * DRIFTER_BOB_AMP
		root.position.y = _base_y + bob
		var sway := DRIFTER_SWAY_AMP * (1.5 if moving else 1.0)
		for tp in _tentacles:
			var ph: float = tp.get_meta("phase")
			tp.rotation.z = sin(t * DRIFTER_SWAY_SPEED + ph) * sway
			tp.rotation.x = cos(t * DRIFTER_SWAY_SPEED * 0.8 + ph) * sway
			(tp.get_child(1) as Node3D).rotation.z = sin(t * DRIFTER_SWAY_SPEED * 1.3 + ph) * sway
		var glow := lerpf(DRIFTER_DAY_GLOW, DRIFTER_NIGHT_GLOW, night)
		for m in _body_mats:
			m.emission_energy_multiplier = glow + flash * FLASH_ENERGY
	elif _skel != null:
		_animate_model(t, anim, night, flash, moving)
	else:
		var speed := STALKER_LEG_SPEED * (STALKER_RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0)
		for lp in _legs:
			var ph: float = lp.get_meta("phase")
			lp.rotation.x = sin(t * speed + ph) * STALKER_LEG_AMP if moving else lerpf(lp.rotation.x, 0.0, 0.2)
		for m in _body_mats:
			m.emission_enabled = flash > 0.01
			m.emission = FLASH_COLOR
			m.emission_energy_multiplier = flash * FLASH_ENERGY
	if death > 0.0:
		root.rotation.z = death * DEATH_TILT
		root.scale = _scale * maxf(0.05, 1.0 - death)
	else:
		root.rotation.z = 0.0
		root.scale = _scale
