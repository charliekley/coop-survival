class_name CreatureVisuals
extends RefCounted
## Creature visuals + animation. Pure presentation (clients and host), driven by the replicated `anim`.
## Forward is -Z. The node origin is the creature's body center.
## Stalkers use the skinned model (generated mesh, rigged by tools/blender/stalker_rig.py) when it
## exists, else a procedural placeholder. Every other kind has a `CreatureShape` (picked by creature id,
## else by behaviour) that drives its model (`CreatureModel`: assets/models/creatures/<id>.glb from
## tools/blender/creatures_models.py, or `params.model`) or, without one, its procedural placeholder.

const STALKER_BODY := Color(0.17, 0.08, 0.27)
const STALKER_EYE := Color(1.0, 0.65, 0.1)
const FLASH_COLOR := Color(1.0, 0.25, 0.2)

## Shapes by creature id, then by behaviour.
const SHAPES_BY_ID := {
	"drifter": "DrifterShape", "wreck_crawler": "CrawlerShape",
	"lantern_grazer": "GrazerShape", "spire_mantis": "MantisShape", "glimmer_swarm": "SwarmShape",
	"burrow_maw": "MawShape", "moss_leviathan": "LeviathanShape",
}
const SHAPES_BY_BEHAVIOUR := {
	"passive_grazer": "DrifterShape", "guardian": "CrawlerShape",
	"ambusher": "MantisShape", "swarm": "SwarmShape", "titan": "LeviathanShape",
}

const STALKER_LEG_PAIRS: int = 3
const STALKER_LEG_SPACING: float = 0.55
const STALKER_LEG_SPEED: float = 7.0
const STALKER_RUN_MULT: float = 1.8
const STALKER_LEG_AMP: float = 0.7
const STALKER_EYE_ENERGY: float = 3.0

## Modelled stalker: a Skeleton3D with bones Spine0..2, Neck, Head, Tail0..N and per leg
## Leg<i>_Upper / Leg<i>_Lower, animated procedurally. Its material's emission texture is the spine glow.
const STALKER_MODEL := "res://assets/models/creatures/stalker.glb"
const STALKER_LEG_SWING: float = 0.4
## Gait cadence follows ground speed so feet don't skate: leg-cycle radians per metre travelled
## (a tripod stance covers about 2 * leg length * sin(swing) per half cycle), capped for sprints.
const GAIT_RAD_PER_METRE: float = 4.8
const GAIT_MAX_RATE: float = 26.0
## How fast the gait fades in and out when the stalker starts or stops.
const GAIT_BLEND_RATE: float = 6.0
## Ignore position jumps bigger than this per frame (spawn, teleport) when measuring speed.
const GAIT_MAX_STEP: float = 2.0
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
const STALKER_GLOW_NIGHT: float = 2.2

## Pose blending (per second).
const POSE_RATE: float = 8.0
const POUNCE_RATE: float = 16.0
const FLINCH_RATE: float = 18.0
## Crouched creep (STALK): body low, knees up, head low but looking ahead, slow deliberate steps.
const CROUCH_DROP: float = 0.32
const CROUCH_SPINE: float = -0.1
const CROUCH_NECK: float = -0.3
const CROUCH_HEAD: float = 0.3
## Spider crouch: thighs roll up and out, shins splay out too, so the body sinks about a quarter metre with the
## feet still planted (the body height follows the feet).
const CROUCH_KNEE_UP: float = 0.55
const CROUCH_SHIN: float = -0.8
const CROUCH_TAIL: float = -0.15
const CROUCH_GAIT: float = 0.55
const CROUCH_STRIDE: float = 0.6
## Pounce: front rears up, forelegs reach, hind legs kick back, a short arc through the air.
const POUNCE_SPINE: float = 0.28
const POUNCE_HEAD: float = 0.3
const POUNCE_FORE: float = 0.75
const POUNCE_HIND: float = -0.6
const POUNCE_TAIL: float = 0.25
const POUNCE_ARC_HEIGHT: float = 0.7
const POUNCE_ARC_TIME: float = 0.38
## Flinch: rears back from the light, head pulled up and away, forelegs up, a shiver.
const FLINCH_SPINE: float = 0.22
const FLINCH_NECK: float = 0.5
const FLINCH_HEAD: float = -0.25
const FLINCH_FORE: float = -0.35
const FLINCH_SHAKE: float = 0.05
const FLINCH_SHAKE_SPEED: float = 38.0
const FLINCH_HIT: float = 0.7
## Death: legs buckle outward, belly to the ground, rolls half onto its side, head and tail go limp.
const DEATH_DROP: float = 0.62
const DEATH_ROLL: float = 0.5
const DEATH_SPLAY: float = 0.8
const DEATH_CURL: float = 1.1
const DEATH_NECK: float = -0.45
const DEATH_SINK_START: float = 0.8
const DEATH_SINK: float = 0.25
## Idle: slow head turns and bursts of sniffing.
const IDLE_HEAD_TURN: float = 0.5
const IDLE_TURN_SPEED: float = 0.45
const SNIFF_PERIOD: float = 4.5
const SNIFF_LENGTH: float = 0.9
const SNIFF_AMP: float = 0.07
const SNIFF_SPEED: float = 55.0
## Stalking: the head tracks steadily, a slight weave.
const STALK_HEAD_WEAVE: float = 0.12

const FLASH_ENERGY: float = 2.0
const DEATH_TILT: float = 1.4
const DEFAULT_DELTA: float = 1.0 / 60.0

var root: Node3D
var _legs: Array[Node3D] = []
var _body_mats: Array[StandardMaterial3D] = []
var _phase_seed: float = 0.0
var _scale: Vector3 = Vector3.ONE
var _shape: CreatureShape
var _skel: Skeleton3D
## Per animated bone: {bone, rest (Quaternion), axis (bone-local pitch axis), yaw, roll, phase, ...}
var _leg_bones: Array[Dictionary] = []
var _tail_bones: Array[Dictionary] = []
var _head_bone: Dictionary = {}
var _neck_bone: Dictionary = {}
var _spine_bones: Array[Dictionary] = []
var _breath_bone: Dictionary = {}
var _head_angle: float = 0.0
var _glow_mats: Array[StandardMaterial3D] = []
# Pose weights (0..1), blended toward the current anim.
var _crouch: float = 0.0
var _pounce: float = 0.0
var _flinch: float = 0.0
var _idle: float = 0.0
var _pounce_t: float = 0.0
var _last_anim: int = -1
# Gait driven by measured ground speed.
var _gait_phase: float = 0.0
var _gait_w: float = 0.0
var _last_pos: Vector3 = Vector3.INF
var _ground_speed: float = 0.0
var _speed_measured: bool = false
# Rest mean foot height (skeleton space); the body is lifted or lowered to keep the feet there.
var _rest_foot_y: float = 0.0


## behaviour: CreatureDef.behaviour; visual_id: creature id (picks the shape and its default model);
## model_path: overrides the model ("" = `CreatureModel.path_for(visual_id)`; a missing file = procedural).
func build(behaviour: String, phase_seed: float, visual_id: String = "", model_path: String = "") -> Node3D:
	_phase_seed = phase_seed
	root = Node3D.new()
	root.name = "Visual"
	var shape_class := str(SHAPES_BY_ID.get(visual_id, SHAPES_BY_BEHAVIOUR.get(behaviour, "")))
	if shape_class != "":
		_shape = _new_shape(shape_class)
		_shape.build(root, phase_seed, model_path if model_path != "" else CreatureModel.path_for(visual_id))
	elif not _build_stalker_model():
		_build_stalker(STALKER_BODY, STALKER_EYE)
	return root


const REGIONAL_TINT := {
	"grove": Color("c29fff"),
	"badlands": Color("ffa971"),
	"barrens": Color("9dcde3"),
	"meadow": Color("d6ffec"),
}


## Applied once at spawn. Walking across a biome edge cannot recolor a living animal.
func set_region(region: String) -> void:
	var tint: Color = REGIONAL_TINT.get(region,Color.WHITE)
	for mat in _glow_mats:
		mat.albedo_color = tint
	if _shape == null or _shape.model == null:
		return
	for source in _shape.model.get_materials():
		var mat := source as StandardMaterial3D
		if mat == null:
			continue
		mat.albedo_color = tint
		if _shape is DrifterShape:
			mat.backlight_enabled = true
			mat.backlight = Color(.58,.32,.46)
			mat.roughness = .39
			mat.rim = .68
			mat.normal_scale = .17
		elif _shape is CrawlerShape or _shape is MantisShape:
			mat.roughness = .52
			mat.normal_scale = .85


static func _new_shape(class_id: String) -> CreatureShape:
	match class_id:
		"DrifterShape":
			return DrifterShape.new()
		"CrawlerShape":
			return CrawlerShape.new()
		"GrazerShape":
			return GrazerShape.new()
		"MantisShape":
			return MantisShape.new()
		"SwarmShape":
			return SwarmShape.new()
		"MawShape":
			return MawShape.new()
		_:
			return LeviathanShape.new()


## True when an imported model (the rigged stalker or a shape's model) is drawn, not a placeholder.
func has_model() -> bool:
	return _skel != null or (_shape != null and _shape.has_model())


## The placeholder shape (new kinds), or null.
func get_shape() -> CreatureShape:
	return _shape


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
			CreatureModel.fix_generated_surface(m)
			mi.set_surface_override_material(i, m)
			m.emission_enabled = true
			m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
			m.emission = Color.BLACK
			_glow_mats.append(m)
	_setup_bones()
	return true


## Bone entry with bone-local axes for model-space pitch (X), yaw (Y) and roll (Z).
func _bone_entry(bone_name: String, model_axis: Vector3, phase: float = 0.0) -> Dictionary:
	var b := _skel.find_bone(bone_name)
	if b < 0:
		return {}
	var inv := _skel.get_bone_global_rest(b).basis.inverse()
	return {
		"bone": b,
		"rest": _skel.get_bone_rest(b).basis.get_rotation_quaternion(),
		"axis": (inv * model_axis).normalized(),
		"pitch": (inv * Vector3.RIGHT).normalized(),
		"yaw": (inv * Vector3.UP).normalized(),
		"roll": (inv * Vector3.BACK).normalized(),
		"phase": phase,
	}


## The foot, in the lower-leg bone's own space: the rig points each lower bone (+Y) from the knee to
## the foot, and the feet sit on the bottom of the mesh.
func _foot_offset(lower: int) -> Vector3:
	var g := _skel.get_bone_global_rest(lower)
	var dir := g.basis.y.normalized()
	var floor_y := 0.0
	for mi: MeshInstance3D in _skel.find_children("*", "MeshInstance3D", true, false):
		floor_y = minf(floor_y, mi.get_aabb().position.y)
	for mi: MeshInstance3D in _skel.get_parent().find_children("*", "MeshInstance3D", true, false):
		floor_y = minf(floor_y, mi.get_aabb().position.y)
	if dir.y > -0.1:
		return Vector3.ZERO
	var length := (floor_y - g.origin.y) / dir.y
	return Vector3(0.0, length / g.basis.y.length(), 0.0)


## Mean foot height in skeleton space, at rest or in the current pose. The mean (not the lowest) so a
## tilted body stays tilted instead of being lifted, and stepping legs give a light body bob.
func _mean_foot_y(at_rest: bool) -> float:
	var total := 0.0
	var count := 0
	for leg in _leg_bones:
		var lower: Dictionary = leg["lower"]
		if lower.is_empty():
			continue
		var b: int = lower["bone"]
		var t := _skel.get_bone_global_rest(b) if at_rest else _posed_global(b)
		total += (t * (leg["foot"] as Vector3)).y
		count += 1
	return total / float(count) if count > 0 else 0.0


## A bone's skeleton-space transform from the poses set this frame (the skeleton's own global poses
## only refresh later in the frame).
func _posed_global(bone: int) -> Transform3D:
	var parent := _skel.get_bone_parent(bone)
	var local := _skel.get_bone_pose(bone)
	return local if parent < 0 else _posed_global(parent) * local


## Finds the legs (tripod gait: alternate legs on each side, opposite on the other), tail, spine and head.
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
			entry["foot"] = _foot_offset(_skel.find_bone("Leg%d_Lower" % n))
			# +1 on the right (x > 0); front -1 .. back +1.
			entry["side"] = 1.0 if side == 1 else -1.0
			entry["front"] = -1.0 + 2.0 * float(rank) / maxf(1.0, float(on_side.size() - 1))
			_leg_bones.append(entry)
	var k := 0
	while _skel.find_bone("Tail%d" % k) >= 0:
		_tail_bones.append(_bone_entry("Tail%d" % k, Vector3.UP, -float(k) * STALKER_TAIL_LAG))
		k += 1
	for s in 3:
		var e := _bone_entry("Spine%d" % s, Vector3.RIGHT)
		if not e.is_empty():
			_spine_bones.append(e)
	_rest_foot_y = _mean_foot_y(true)
	_head_bone = _bone_entry("Head", Vector3.RIGHT)
	_neck_bone = _bone_entry("Neck", Vector3.RIGHT)
	_breath_bone = _bone_entry("Spine1", Vector3.RIGHT)


func _pose(entry: Dictionary, angle: float) -> void:
	if entry.is_empty():
		return
	var rest: Quaternion = entry["rest"]
	_skel.set_bone_pose_rotation(entry["bone"], rest * Quaternion(entry["axis"], angle))


## Rest rotation then model-space pitch, yaw and roll (radians, small angles).
func _pose3(entry: Dictionary, pitch: float, yaw: float, roll: float) -> void:
	if entry.is_empty():
		return
	var rest: Quaternion = entry["rest"]
	var q := rest * Quaternion(entry["yaw"], yaw) * Quaternion(entry["pitch"], pitch) * Quaternion(entry["roll"], roll)
	_skel.set_bone_pose_rotation(entry["bone"], q)


func _blend_poses(anim: int, flash: float, delta: float) -> void:
	_crouch = CreatureShape.smooth(_crouch, 1.0 if anim == CreatureAI.Anim.STALK else 0.0, POSE_RATE, delta)
	_pounce = CreatureShape.smooth(_pounce, 1.0 if anim == CreatureAI.Anim.POUNCE else 0.0, POUNCE_RATE, delta)
	var flinch_target := maxf(1.0 if anim == CreatureAI.Anim.FLINCH else 0.0, flash * FLINCH_HIT)
	_flinch = CreatureShape.smooth(_flinch, flinch_target, FLINCH_RATE, delta)
	_idle = CreatureShape.smooth(_idle, 1.0 if anim == CreatureAI.Anim.IDLE else 0.0, POSE_RATE * 0.5, delta)
	if anim == CreatureAI.Anim.POUNCE:
		_pounce_t = 0.0 if _last_anim != CreatureAI.Anim.POUNCE else _pounce_t + delta
	_last_anim = anim


func _animate_model(t: float, anim: int, night: float, flash: float, death: float, moving: bool, delta: float) -> void:
	_blend_poses(anim, flash, delta)
	_measure_speed(delta)
	# Not in a scene (tests, previews): nothing to measure, so walk at the nominal cadence.
	var walking := moving and (_ground_speed > 0.05 or not _speed_measured)
	_gait_w = CreatureShape.smooth(_gait_w, 1.0 if walking else 0.0, GAIT_BLEND_RATE, delta)
	var swing := STALKER_LEG_SWING * lerpf(1.0, CROUCH_STRIDE, _crouch)
	# Shorter crouched strides need a quicker cadence for the same speed.
	var rate := minf(_ground_speed * GAIT_RAD_PER_METRE / lerpf(1.0, CROUCH_STRIDE, _crouch), GAIT_MAX_RATE)
	if not _speed_measured:
		rate = STALKER_LEG_SPEED * (STALKER_RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0)
	elif not walking:
		rate = STALKER_LEG_SPEED * CROUCH_GAIT
	_gait_phase = fmod(_gait_phase + rate * delta, TAU * 64.0)
	var gait := _gait_w * (1.0 - _pounce) * (1.0 - death)
	for leg in _leg_bones:
		var ph := _gait_phase + float(leg["phase"])
		var side: float = leg["side"]
		var front: float = leg["front"]
		# Pounce: forelegs reach forward, hind legs kick back. Flinch: forelegs come up off the ground.
		var reach := lerpf(POUNCE_FORE, POUNCE_HIND, (front + 1.0) * 0.5) * _pounce
		var raise := FLINCH_FORE * maxf(0.0, -front) * _flinch
		var upper_pitch := sin(ph) * swing * gait + reach + raise
		var upper_roll := side * (CROUCH_KNEE_UP * _crouch + DEATH_SPLAY * death)
		_pose3(leg, upper_pitch, 0.0, upper_roll)
		# The knee bends while the foot swings forward, so it lifts instead of dragging.
		var knee := -maxf(0.0, cos(ph)) * STALKER_KNEE_LIFT * gait
		var lower_roll := -side * (CROUCH_SHIN * _crouch) + side * DEATH_CURL * death
		_pose3(leg["lower"], knee, 0.0, lower_roll)
	var limp := 1.0 - death
	var sway := STALKER_TAIL_SWAY * (1.6 if moving else 1.0) * limp * (1.0 - _pounce)
	var tail_lift := (CROUCH_TAIL * _crouch + POUNCE_TAIL * _pounce) / maxf(1.0, float(_tail_bones.size()))
	for tb in _tail_bones:
		_pose3(tb, tail_lift, sin(t * STALKER_TAIL_SPEED + _phase_seed + float(tb["phase"])) * sway, 0.0)
	var spine_pitch := CROUCH_SPINE * _crouch + POUNCE_SPINE * _pounce + FLINCH_SPINE * _flinch
	for sb in _spine_bones:
		if sb == _breath_bone:
			continue
		_pose3(sb, spine_pitch / float(_spine_bones.size()), 0.0, 0.0)
	_pose3(_breath_bone, spine_pitch / float(maxi(1, _spine_bones.size())) \
		+ sin(t * STALKER_BREATH_SPEED + _phase_seed) * STALKER_BREATH * limp, 0.0, 0.0)
	# Neck: idle head turns and sniffing; low and steady while stalking; pulled back in a flinch.
	var sniff_phase := fposmod(t + _phase_seed * 3.0, SNIFF_PERIOD)
	var sniff := sin(t * SNIFF_SPEED) * SNIFF_AMP * _idle if sniff_phase < SNIFF_LENGTH else 0.0
	var turn := sin(t * IDLE_TURN_SPEED + _phase_seed) * IDLE_HEAD_TURN * _idle
	turn += sin(t * 1.3 + _phase_seed) * STALK_HEAD_WEAVE * _crouch
	var neck_pitch := CROUCH_NECK * _crouch + FLINCH_NECK * _flinch + DEATH_NECK * death + sniff
	_pose3(_neck_bone, neck_pitch, turn * limp, sin(t * FLINCH_SHAKE_SPEED) * FLINCH_SHAKE * _flinch)
	var lunge := STALKER_HEAD_LUNGE if anim == CreatureAI.Anim.ATTACK else 0.0
	_head_angle = move_toward(_head_angle, lunge, STALKER_HEAD_SPEED * DEFAULT_DELTA)
	var head_pitch := _head_angle + sin(t * 0.9 + _phase_seed) * STALKER_HEAD_SWAY * limp \
		+ CROUCH_HEAD * _crouch + POUNCE_HEAD * _pounce + FLINCH_HEAD * _flinch
	_pose(_head_bone, head_pitch)
	# Whole body: crouch drop, the pounce arc, the flinch shiver, the death slump.
	var arc := sin(PI * clampf(_pounce_t / POUNCE_ARC_TIME, 0.0, 1.0)) * POUNCE_ARC_HEIGHT * _pounce
	var sink := maxf(0.0, death - DEATH_SINK_START) / (1.0 - DEATH_SINK_START) * DEATH_SINK
	# Keep the feet on the ground: crouching folds the legs, so the body drops with them
	# instead of the feet sinking through the terrain (off during the pounce leap and the death slump).
	var plant := (_rest_foot_y - _mean_foot_y(false)) * root.scale.y * (1.0 - _pounce) * (1.0 - death)
	root.position = Vector3(sin(t * FLINCH_SHAKE_SPEED * 0.7) * FLINCH_SHAKE * _flinch,
			plant + arc - DEATH_DROP * death - sink, FLINCH_SHAKE * 2.0 * _flinch)
	root.rotation.z = DEATH_ROLL * death * death
	var glow := lerpf(STALKER_GLOW_DAY, STALKER_GLOW_NIGHT, night) * (1.0 - death * 0.9)
	for m in _glow_mats:
		m.emission_energy_multiplier = maxf(glow, 0.01)
		# Emission (ADD) = (colour + glow texture) x energy: the hit flash rides on the colour.
		m.emission = FLASH_COLOR * (flash * FLASH_ENERGY / maxf(glow, 0.01))


## Horizontal ground speed of the drawn model, smoothed (drives the gait cadence).
func _measure_speed(delta: float) -> void:
	if not root.is_inside_tree() or delta <= 0.0:
		return
	var p := root.get_parent_node_3d().global_position if root.get_parent_node_3d() != null else root.global_position
	if _last_pos != Vector3.INF:
		var step := Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
		if step < GAIT_MAX_STEP:
			_ground_speed = CreatureShape.smooth(_ground_speed, step / delta, GAIT_BLEND_RATE * 2.0, delta)
			_speed_measured = true
	_last_pos = p


## Current animated angle of the head bone (tests).
func get_head_angle() -> float:
	return _head_angle


## Current pose weights (tests): {"crouch", "pounce", "flinch", "idle"}.
func get_pose_weights() -> Dictionary:
	return {"crouch": _crouch, "pounce": _pounce, "flinch": _flinch, "idle": _idle}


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


## t: seconds; anim: CreatureAI.Anim; night: 0..1; flash: 0..1 hit flash; death: 0..1 death progress;
## delta: frame time (pose blending).
func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float = DEFAULT_DELTA) -> void:
	if root == null:
		return
	var moving := anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN or anim == CreatureAI.Anim.STALK
	if _shape != null:
		_shape.animate(t, anim, night, flash, death, delta)
		return
	if _skel != null:
		_animate_model(t, anim, night, flash, death, moving, delta)
		return
	# Placeholder stalker: gait, plus the crouch and the pounce hop from the poses.
	_blend_poses(anim, flash, delta)
	var speed := STALKER_LEG_SPEED * (STALKER_RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0)
	for lp in _legs:
		var ph: float = lp.get_meta("phase")
		lp.rotation.x = sin(t * speed + ph) * STALKER_LEG_AMP if moving else lerpf(lp.rotation.x, 0.0, 0.2)
	for m in _body_mats:
		m.emission_enabled = flash > 0.01
		m.emission = FLASH_COLOR
		m.emission_energy_multiplier = flash * FLASH_ENERGY
	var arc := sin(PI * clampf(_pounce_t / POUNCE_ARC_TIME, 0.0, 1.0)) * POUNCE_ARC_HEIGHT * _pounce
	root.position.y = -CROUCH_DROP * _crouch * _scale.y + arc
	root.rotation.x = POUNCE_SPINE * _pounce + FLINCH_SPINE * _flinch
	if death > 0.0:
		root.rotation.z = death * DEATH_TILT
		root.scale = _scale * maxf(0.05, 1.0 - death)
	else:
		root.rotation.z = 0.0
		root.scale = _scale


func juvenile_coat() -> void:
	if _shape == null or _shape.model == null:
		return
	for source in _shape.model.get_materials():
		var mat := source as StandardMaterial3D
		if mat != null:
			mat.albedo_color = mat.albedo_color.lerp(Color("ffb462"),.72)
