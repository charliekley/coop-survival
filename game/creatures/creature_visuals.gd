class_name CreatureVisuals
extends RefCounted
## Creature visuals + animation. Pure presentation (clients and host).
## Forward is -Z. The node origin is the creature's body center.
## Stalkers use the Blender model (tools/blender/stalker.py) when it exists; everything else, and the
## stalker without its model, uses procedural placeholder shapes.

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

## Modelled stalker: nodes Body, Jaw, Tail, Leg_<pair>_<L|R> (origins at their pivots).
const STALKER_MODEL := "res://assets/models/creatures/stalker.glb"
const STALKER_GLOW_MATERIAL := "StalkerGlow"
const STALKER_TAIL_SWAY: float = 0.18
const STALKER_TAIL_SPEED: float = 1.7
const STALKER_JAW_OPEN: float = 0.45
const STALKER_JAW_SPEED: float = 12.0
const STALKER_MODEL_LEG_AMP: float = 0.45
const STALKER_GLOW_DAY: float = 0.5
const STALKER_GLOW_NIGHT: float = 1.4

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
var _tail: Node3D
var _jaw: Node3D
var _glow_mats: Array[StandardMaterial3D] = []
var _glow_base: Array[float] = []
var _leg_amp: float = STALKER_LEG_AMP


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
	return _tail != null


## Loads the Blender stalker. Materials are duplicated per creature so hit flashes stay local.
func _build_stalker_model() -> bool:
	if not ResourceLoader.exists(STALKER_MODEL):
		return false
	var scene := load(STALKER_MODEL) as PackedScene
	if scene == null:
		return false
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	root.add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as StandardMaterial3D
			mi.set_surface_override_material(i, m)
			if src.resource_name == STALKER_GLOW_MATERIAL:
				_glow_mats.append(m)
				_glow_base.append(m.emission_energy_multiplier)
			else:
				m.vertex_color_use_as_albedo = true  # baked ambient occlusion from tools/blender
				_body_mats.append(m)
	for pair in STALKER_LEG_PAIRS:
		for side: String in ["L", "R"]:
			var leg := model.find_child("Leg_%d_%s" % [pair, side], true, false) as Node3D
			if leg == null:
				continue
			leg.set_meta("phase", PI * float((pair + (1 if side == "R" else 0)) % 2))
			leg.set_meta("rest", leg.rotation.x)
			_legs.append(leg)
	_tail = model.find_child("Tail", true, false) as Node3D
	_jaw = model.find_child("Jaw", true, false) as Node3D
	_leg_amp = STALKER_MODEL_LEG_AMP
	return _tail != null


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
	else:
		var speed := STALKER_LEG_SPEED * (STALKER_RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0)
		for lp in _legs:
			var ph: float = lp.get_meta("phase")
			var rest: float = lp.get_meta("rest", 0.0)
			lp.rotation.x = rest + sin(t * speed + ph) * _leg_amp if moving else lerpf(lp.rotation.x, rest, 0.2)
		if _tail != null:
			_tail.rotation.y = sin(t * STALKER_TAIL_SPEED + _phase_seed) * STALKER_TAIL_SWAY * (1.6 if moving else 1.0)
		if _jaw != null:
			var target := -STALKER_JAW_OPEN if anim == CreatureAI.Anim.ATTACK else 0.0
			_jaw.rotation.x = move_toward(_jaw.rotation.x, target, STALKER_JAW_SPEED * 0.016)
		var glow := lerpf(STALKER_GLOW_DAY, STALKER_GLOW_NIGHT, night)
		for i in _glow_mats.size():
			_glow_mats[i].emission_energy_multiplier = _glow_base[i] * glow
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
