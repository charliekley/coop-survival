class_name LeviathanShape
extends CreatureShape
## Moss leviathan: an enormous body on four pillar legs with a mossy back sprouting a small forest of violet
## glowing fungus, a low drooping head with hanging tendrils. Walks with a slow heavy sway. Root origin is
## the body centre (hover = its height).
## Model parts (assets/models/creatures/moss_leviathan.glb, cut from a generated mesh by
## tools/blender/leviathan_parts.py): Body (hide, mossy back, mushrooms) with a child Head (neck pivot)
## whose children are Tendril<i> (root pivots); Leg0..3 (hip pivots; side from x) each with a child
## Leg<i>_Lower (knee pivot). The knees bend while a foot swings forward.

const HIDE := Color(0.27, 0.3, 0.27)
const MOSS := Color(0.24, 0.42, 0.22)
const STEM := Color(0.75, 0.7, 0.8)
const FUNGUS := Color(0.75, 0.3, 1.0)
const TENDRIL := Color(0.35, 0.45, 0.3)
const BODY_SCALE := Vector3(3.6, 2.3, 6.0)
const MOSS_SCALE := Vector3(3.3, 1.2, 5.5)
## Height of the moss cap's centre on the body.
const MOSS_Y: float = 1.35
const HEAD_POS := Vector3(0, -1.0, -6.0)
const HEAD_SCALE := Vector3(1.2, 1.0, 1.5)
const HIP_Y: float = -1.3
const HIPS: Array[Vector2] = [Vector2(2.4, -3.4), Vector2(-2.4, -3.4), Vector2(2.4, 3.4), Vector2(-2.4, 3.4)]
const LEG_LEN: float = 5.8
## Placeholder knee: this fraction of the leg down from the hip.
const KNEE_FRAC: float = 0.5
const LEG_RADIUS: float = 0.7
const FUNGI: int = 26
## Fungus stem height and cap radius ranges (m).
const STEM_MIN: float = 0.6
const STEM_MAX: float = 2.2
const CAP_MIN: float = 0.35
const CAP_MAX: float = 0.9
const TENDRILS: int = 6
const STEP_SPEED: float = 1.85
const LEG_SWING: float = 0.22
## Knee bend (radians, the foot swings back) at the middle of a forward step.
const KNEE_BEND: float = 0.45
const BODY_ROLL: float = 0.035
const BODY_BOB: float = 0.12
const HEAD_BOB: float = 0.08
const GLOW_DAY: float = 0.4
const GLOW_NIGHT: float = 2.8
const COLLAPSE_DROP: float = 5.0
const COLLAPSE_SPLAY: float = 1.2
const COLLAPSE_ROLL: float = 0.35
## Model: legs splay less and fold at the knee, and the belly settles on the ground (it is lower than
## the placeholder's); the head turns less so the cut at the neck stays closed.
const MODEL_COLLAPSE_DROP: float = 1.6
const MODEL_COLLAPSE_SPLAY: float = 0.45
const MODEL_COLLAPSE_KNEE: float = 0.9
const HEAD_YAW: float = 0.25
const MODEL_HEAD_YAW: float = 0.1
const TENDRIL_PHASE_STEP: float = 0.9

var _body: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _lowers: Array[Node3D] = []
var _tendrils: Array[Node3D] = []
var _glow_mat: StandardMaterial3D
var _walk: float = 0.0


func _bind_model() -> void:
	_body = need("Body")
	_head = need("Head", _body)
	_tendrils = model.parts("Tendril")
	for i in _tendrils.size():
		_tendrils[i].set_meta("phase", float(i) * TENDRIL_PHASE_STEP)
	_legs = model.parts("Leg")
	for i in _legs.size():
		var lp := _legs[i]
		# Diagonal pairs move together (a slow trot).
		var diagonal := signf(lp.position.x) * signf(lp.position.z)
		lp.set_meta("phase", 0.0 if diagonal < 0.0 else PI)
		_lowers.append(need("Leg%d_Lower" % i, lp))


func _build() -> void:
	_body = pivot(root, Vector3.ZERO)
	var hide := mat(HIDE)
	var b := mesh(_body, sphere(1.0, 14), hide)
	b.scale = BODY_SCALE
	var moss := mesh(_body, sphere(1.0, 12), mat(MOSS), Vector3(0, MOSS_Y, 0))
	moss.scale = MOSS_SCALE
	_glow_mat = mat(FUNGUS, true, GLOW_DAY)
	var stem_mat := mat(STEM)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(phase * 997.0) + 5
	for i in FUNGI:
		var u := rng.randf_range(-1.0, 1.0)
		var v := rng.randf_range(-1.0, 1.0)
		# On the moss ellipsoid's surface, 60% of the way out at most.
		var top := sqrt(maxf(0.0, 1.0 - 0.36 * (u * u + v * v)))
		var base := Vector3(u * MOSS_SCALE.x * 0.6, MOSS_Y + MOSS_SCALE.y * top - 0.1, v * MOSS_SCALE.z * 0.6)
		var h := rng.randf_range(STEM_MIN, STEM_MAX)
		mesh(_body, cylinder(0.06, 0.1, h, 5), stem_mat, base + Vector3(0, h * 0.5, 0))
		var cap := mesh(_body, sphere(rng.randf_range(CAP_MIN, CAP_MAX), 8), _glow_mat, base + Vector3(0, h, 0))
		cap.scale = Vector3(1.0, 0.45, 1.0)
	_head = pivot(_body, HEAD_POS)
	var head := mesh(_head, sphere(1.0, 10), hide)
	head.scale = HEAD_SCALE
	var eye_mat := mat(FUNGUS.lightened(0.3), true, GLOW_DAY)
	for side in [-1.0, 1.0]:
		mesh(_head, sphere(0.12, 6), eye_mat, Vector3(side * 0.7, 0.2, -1.2))
	var tendril_mat := mat(TENDRIL)
	for i in TENDRILS:
		var a := (float(i) / float(TENDRILS - 1) - 0.5) * 1.6
		var tp := pivot(_head, Vector3(sin(a) * 0.9, -0.6, -0.9 - cos(a) * 0.3))
		mesh(tp, cylinder(0.02, 0.08, 1.6, 4), tendril_mat, Vector3(0, -0.8, 0))
		tp.set_meta("phase", float(i) * TENDRIL_PHASE_STEP)
		_tendrils.append(tp)
	var leg_mat := mat(HIDE.darkened(0.15))
	for i in HIPS.size():
		var hp := HIPS[i]
		var lp := pivot(root, Vector3(hp.x, HIP_Y, hp.y))
		var upper := LEG_LEN * KNEE_FRAC
		var lower := LEG_LEN - upper
		var knee_r := lerpf(LEG_RADIUS * 0.8, LEG_RADIUS, KNEE_FRAC)
		mesh(lp, cylinder(LEG_RADIUS * 0.8, knee_r, upper, 8), leg_mat, Vector3(0, -upper * 0.5, 0))
		mesh(lp, sphere(knee_r, 8), leg_mat, Vector3(0, -upper, 0))
		var kp := pivot(lp, Vector3(0, -upper, 0))
		mesh(kp, cylinder(knee_r, LEG_RADIUS, lower, 8), leg_mat, Vector3(0, -lower * 0.5, 0))
		mesh(kp, cylinder(LEG_RADIUS * 1.3, LEG_RADIUS * 1.1, 0.35, 8), leg_mat, Vector3(0, -lower + 0.1, 0))
		# Diagonal pairs move together (a slow trot).
		lp.set_meta("phase", 0.0 if (i == 0 or i == 3) else PI)
		_legs.append(lp)
		_lowers.append(kp)


## The knee pivots (Leg<i>_Lower), one per leg.
func get_knees() -> Array[Node3D]:
	return _lowers


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	_walk = smooth(_walk, 1.0 if anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN else 0.0, 1.5, delta)
	var cycle := t * STEP_SPEED
	for i in _legs.size():
		var lp := _legs[i]
		var ph: float = lp.get_meta("phase")
		lp.rotation.x = sin(cycle + ph) * LEG_SWING * _walk
		# The foot swings forward while cos > 0: lift it by bending the knee.
		_lowers[i].rotation.x = -maxf(0.0, cos(cycle + ph)) * KNEE_BEND * _walk
	_body.rotation.z = sin(cycle) * BODY_ROLL * _walk
	_body.position.y = absf(sin(cycle)) * BODY_BOB * _walk
	_head.rotation.x = sin(cycle * 2.0) * HEAD_BOB * _walk + sin(t * 0.4 + phase) * HEAD_BOB
	_head.rotation.y = sin(t * 0.23 + phase) * (MODEL_HEAD_YAW if model != null else HEAD_YAW)
	for tp in _tendrils:
		var ph: float = tp.get_meta("phase")
		tp.rotation.x = sin(t * 1.1 + ph) * 0.2
		tp.rotation.z = cos(t * 0.9 + ph) * 0.15
	var glow := lerpf(GLOW_DAY, GLOW_NIGHT, night) * (0.9 + 0.1 * sin(t * 0.7 + phase))
	if model != null:
		model.set_glow(1.0, glow)
	else:
		_glow_mat.emission_energy_multiplier = glow
	flash_bodies(flash)
	if death > 0.0:
		# Legs buckle and the body settles to the ground, rolling onto its side.
		var splay := MODEL_COLLAPSE_SPLAY if model != null else COLLAPSE_SPLAY
		for i in _legs.size():
			_legs[i].rotation.z = signf(_legs[i].position.x) * death * splay
			if model != null:
				_lowers[i].rotation.x = -death * MODEL_COLLAPSE_KNEE
		root.position.y = -death * (MODEL_COLLAPSE_DROP if model != null else COLLAPSE_DROP)
		root.rotation.z = death * COLLAPSE_ROLL
