class_name LeviathanShape
extends CreatureShape
## Moss leviathan: an enormous body on four pillar legs with a mossy back sprouting a small forest of violet
## glowing fungus, a low drooping head with hanging tendrils. Walks with a slow heavy sway. Root origin is
## the body centre (hover = its height).
## Model parts (assets/models/creatures/moss_leviathan.glb): Body (hide, mossy back, fungus forest) with a
## child Head (neck pivot) whose children are Tendril0..5 (top pivots); Leg0..3 (hip pivots; side from x).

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
const BODY_ROLL: float = 0.035
const BODY_BOB: float = 0.12
const HEAD_BOB: float = 0.08
const GLOW_DAY: float = 0.4
const GLOW_NIGHT: float = 5.0
const COLLAPSE_DROP: float = 5.0
const TENDRIL_PHASE_STEP: float = 0.9

var _body: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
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
	for lp in _legs:
		# Diagonal pairs move together (a slow trot).
		var diagonal := signf(lp.position.x) * signf(lp.position.z)
		lp.set_meta("phase", 0.0 if diagonal < 0.0 else PI)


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
		mesh(lp, cylinder(LEG_RADIUS * 0.8, LEG_RADIUS, LEG_LEN, 8), leg_mat, Vector3(0, -LEG_LEN * 0.5, 0))
		mesh(lp, cylinder(LEG_RADIUS * 1.3, LEG_RADIUS * 1.1, 0.35, 8), leg_mat, Vector3(0, -LEG_LEN + 0.1, 0))
		# Diagonal pairs move together (a slow trot).
		lp.set_meta("phase", 0.0 if (i == 0 or i == 3) else PI)
		_legs.append(lp)


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	_walk = smooth(_walk, 1.0 if anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN else 0.0, 1.5, delta)
	var cycle := t * STEP_SPEED
	for lp in _legs:
		var ph: float = lp.get_meta("phase")
		lp.rotation.x = sin(cycle + ph) * LEG_SWING * _walk
	_body.rotation.z = sin(cycle) * BODY_ROLL * _walk
	_body.position.y = absf(sin(cycle)) * BODY_BOB * _walk
	_head.rotation.x = sin(cycle * 2.0) * HEAD_BOB * _walk + sin(t * 0.4 + phase) * HEAD_BOB
	_head.rotation.y = sin(t * 0.23 + phase) * 0.25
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
		for lp in _legs:
			lp.rotation.z = signf(lp.position.x) * death * 1.2
		root.position.y = -death * COLLAPSE_DROP
		root.rotation.z = death * 0.35
