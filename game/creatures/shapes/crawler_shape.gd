class_name CrawlerShape
extends CreatureShape
## Wreck crawler: a squat crab-like scavenger (the planet's decomposer for starship alloys) whose shell has
## fused with scrap plates and cable, with glowing orange heat vents on its back. Scuttles on its legs,
## creeps low with its claws (or front palps) raised when it stalks, leaps at you, snaps, rears up when
## hit and dies on its back with its legs curled.
## Model parts (assets/models/creatures/wreck_crawler.glb, cut from a generated mesh by
## tools/blender/crawler_parts.py): Body (carapace, head, vents) with children Claw0/Claw1 (shoulder
## pivot; side from x; the image-to-3D model's small front palps), each optionally with a child
## Claw<i>_Pincer (moving finger; the generated model has none, so it is a stand-in); Leg0..N, any
## number (hip pivot; side from x, front to back by z) each with a child Leg<i>_Lower (knee pivot).
## Legs on one side alternate, and the two sides step in antiphase (tripod with six legs, a diagonal
## trot with four).

const SHELL := Color(0.34, 0.17, 0.11)
const SHELL_PALE := Color(0.55, 0.38, 0.28)
const METAL := Color(0.45, 0.48, 0.53)
const VENT := Color(1.0, 0.48, 0.12)
const EYE := Color(0.35, 1.0, 0.85)
const BODY_SIZE := Vector3(1.25, 0.55, 1.15)
const HIP_X: float = 0.5
const HIP_Z: Array[float] = [-0.2, 0.08, 0.36]
const UPPER_LEN: float = 0.42
const LOWER_LEN: float = 0.5
const LEG_RADIUS: float = 0.05
const SHOULDER := Vector3(0.5, 0.0, -0.35)
const ARM_LEN: float = 0.45
const CLAW_LEN: float = 0.35
## Gait (radians, per second).
const STEP_SPEED: float = 9.0
const RUN_MULT: float = 1.7
const CREEP_MULT: float = 0.5
const LEG_SWING: float = 0.35
const LEG_LIFT: float = 0.35
const KNEE_FOLLOW: float = 0.6
## Poses.
const POSE_RATE: float = 8.0
const FAST_POSE_RATE: float = 16.0
const SNAP_RATE: float = 25.0
const CROUCH_DROP: float = 0.12
const CROUCH_KNEE: float = 0.35
## The shin folds this much more than the thigh lifts, so the feet stay planted while it crouches.
const CROUCH_SHIN_MULT: float = 1.6
const CLAW_IDLE: float = 0.15
const CLAW_RAISED: float = 0.75
const CLAW_STRIKE: float = -0.35
const CLAW_SPREAD: float = 0.35
const PINCER_OPEN: float = 0.55
const CLACK_PERIOD: float = 3.0
const CLACK_LENGTH: float = 0.35
const CLACK_SPEED: float = 30.0
const CLACK_OPEN: float = 0.5
const CLAW_SWAY: float = 0.05
const CLAW_SWAY_SPEED: float = 1.3
const POUNCE_ARC: float = 0.45
const POUNCE_TIME: float = 0.38
const POUNCE_REACH: float = 0.5
## Nose-up pitch (radians) in the air.
const POUNCE_PITCH: float = 0.15
const FLINCH_REAR: float = 0.35
const FLINCH_SHAKE: float = 0.04
const FLINCH_SHAKE_SPEED: float = 40.0
const FLINCH_HIT: float = 0.7
const BREATH: float = 0.012
const BREATH_SPEED: float = 1.6
const DEATH_DROP: float = 0.25
const DEATH_ROLL: float = 1.3
const DEATH_CURL: float = 1.1
const DEATH_LIFT: float = 0.55
const VENT_DAY: float = 1.2
const VENT_NIGHT: float = 3.5
const VENT_PULSE: float = 0.25
const VENT_PULSE_SPEED: float = 2.4

var _body: Node3D
var _claws: Array[Node3D] = []
var _pincers: Array[Node3D] = []
## Per leg: {"upper", "lower", "side" (+1 right), "phase"}.
var _legs: Array[Dictionary] = []
var _vent_mats: Array[StandardMaterial3D] = []
var _crouch: float = 0.0
var _pounce: float = 0.0
var _flinch: float = 0.0
var _strike: float = 0.0
var _pounce_t: float = 0.0
var _last_anim: int = -1


func _bind_model() -> void:
	_body = need("Body")
	_claws = model.parts("Claw")
	for i in _claws.size():
		_pincers.append(need("Claw%d_Pincer" % i, _claws[i]))
	var legs := model.parts("Leg")
	var lowers: Array[Node3D] = []
	for i in legs.size():
		lowers.append(need("Leg%d_Lower" % i, legs[i]))
	_setup_legs(legs, lowers)


func _build() -> void:
	_body = pivot(root, Vector3.ZERO)
	var shell := mesh(_body, sphere(0.5, 14), mat(SHELL))
	shell.scale = BODY_SIZE
	var plate := mesh(_body, box(Vector3(0.45, 0.04, 0.35)), mat(METAL), Vector3(0.15, 0.27, -0.05))
	plate.rotation = Vector3(0.1, 0.4, 0.15)
	for i in 3:
		var vm := mat(VENT, true, VENT_DAY)
		_vent_mats.append(vm)
		mesh(_body, cylinder(0.06, 0.08, 0.1, 8), vm, Vector3((float(i) - 1.0) * 0.2, 0.22, 0.38))
	for side in [-1.0, 1.0]:
		mesh(_body, sphere(0.04, 6), mat(EYE, true, VENT_DAY), Vector3(side * 0.16, 0.25, -0.55))
	var leg_mat := mat(SHELL_PALE)
	var legs: Array[Node3D] = []
	var lowers: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		for z in HIP_Z:
			var hip := pivot(root, Vector3(side * HIP_X, -0.02, z))
			var up := mesh(hip, cylinder(LEG_RADIUS * 0.8, LEG_RADIUS, UPPER_LEN, 6), leg_mat,
					Vector3(side * UPPER_LEN * 0.45, 0.09, 0))
			up.rotation.z = -side * 1.15
			var knee := pivot(hip, Vector3(side * UPPER_LEN * 0.85, 0.18, 0))
			var low := mesh(knee, cylinder(LEG_RADIUS * 0.3, LEG_RADIUS * 0.8, LOWER_LEN, 6), leg_mat,
					Vector3(side * 0.08, -LOWER_LEN * 0.48, 0))
			low.rotation.z = side * 0.3
			legs.append(hip)
			lowers.append(knee)
	_setup_legs(legs, lowers)
	var claw_mat := mat(SHELL)
	for side in [-1.0, 1.0]:
		var sh := pivot(_body, Vector3(side * SHOULDER.x, SHOULDER.y, SHOULDER.z))
		mesh(sh, box(Vector3(0.1, 0.1, ARM_LEN)), claw_mat, Vector3(side * 0.1, 0, -ARM_LEN * 0.5))
		mesh(sh, box(Vector3(0.16, 0.12, CLAW_LEN)), claw_mat, Vector3(side * 0.15, 0, -ARM_LEN - CLAW_LEN * 0.4))
		var jaw := pivot(sh, Vector3(side * 0.05, 0.04, -ARM_LEN - CLAW_LEN * 0.4))
		mesh(jaw, box(Vector3(0.05, 0.06, CLAW_LEN)), mat(SHELL_PALE), Vector3(0, 0, -CLAW_LEN * 0.5))
		_claws.append(sh)
		_pincers.append(jaw)


## Alternating gait for any number of legs: neighbours on a side step in antiphase, and so do the two
## legs of a pair (six legs: a tripod; four: a diagonal trot).
func _setup_legs(legs: Array[Node3D], lowers: Array[Node3D]) -> void:
	for side in [-1.0, 1.0]:
		var on_side: Array[int] = []
		for i in legs.size():
			if signf(legs[i].position.x) == side:
				on_side.append(i)
		on_side.sort_custom(func(a: int, b: int) -> bool: return legs[a].position.z < legs[b].position.z)
		for rank in on_side.size():
			var i := on_side[rank]
			_legs.append({"upper": legs[i], "lower": lowers[i], "side": side,
				"phase": PI * float((rank + (1 if side > 0.0 else 0)) % 2), "front": rank == 0})


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	_crouch = smooth(_crouch, 1.0 if anim == CreatureAI.Anim.STALK else 0.0, POSE_RATE, delta)
	_pounce = smooth(_pounce, 1.0 if anim == CreatureAI.Anim.POUNCE else 0.0, FAST_POSE_RATE, delta)
	_flinch = smooth(_flinch, maxf(1.0 if anim == CreatureAI.Anim.FLINCH else 0.0, flash * FLINCH_HIT), FAST_POSE_RATE, delta)
	_strike = smooth(_strike, 1.0 if anim == CreatureAI.Anim.ATTACK else 0.0, SNAP_RATE, delta)
	if anim == CreatureAI.Anim.POUNCE:
		_pounce_t = 0.0 if _last_anim != CreatureAI.Anim.POUNCE else _pounce_t + delta
	_last_anim = anim
	var live := 1.0 - death
	var moving := anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN or anim == CreatureAI.Anim.STALK
	var speed := STEP_SPEED * (RUN_MULT if anim == CreatureAI.Anim.RUN else 1.0) * lerpf(1.0, CREEP_MULT, _crouch)
	var gait := (1.0 if moving else 0.0) * (1.0 - _pounce) * live
	for leg in _legs:
		var side: float = leg["side"]
		var ph := t * speed + float(leg["phase"]) + phase
		var reach := (POUNCE_REACH if leg["front"] else -POUNCE_REACH) * _pounce
		var lift := maxf(0.0, cos(ph)) * LEG_LIFT * gait
		var up: Node3D = leg["upper"]
		var low: Node3D = leg["lower"]
		up.rotation.y = side * (sin(ph) * LEG_SWING * gait + reach)
		up.rotation.z = side * (lift + CROUCH_KNEE * _crouch + DEATH_LIFT * death)
		low.rotation.z = -side * (lift * KNEE_FOLLOW + CROUCH_KNEE * CROUCH_SHIN_MULT * _crouch - DEATH_CURL * death)
	# Claws: low and twitching at rest, raised and open while it stalks or rears, a snap on the bite.
	var raise := lerpf(CLAW_IDLE, CLAW_RAISED, maxf(_crouch, _flinch))
	var open := maxf(_crouch, _pounce) * (1.0 - _strike)
	var clack_t := fposmod(t + phase * 2.0, CLACK_PERIOD)
	var clack := absf(sin(t * CLACK_SPEED)) * CLACK_OPEN if anim == CreatureAI.Anim.IDLE and clack_t < CLACK_LENGTH else 0.0
	for i in _claws.size():
		var side := signf(_claws[i].position.x)
		_claws[i].rotation.x = (lerpf(raise, CLAW_STRIKE, _strike) + sin(t * CLAW_SWAY_SPEED + float(i) * PI + phase) * CLAW_SWAY) * live
		_claws[i].rotation.y = -side * CLAW_SPREAD * maxf(_crouch, _flinch) * live
		_pincers[i].rotation.y = side * PINCER_OPEN * maxf(open, clack) * live
	_body.position.y = sin(t * BREATH_SPEED + phase) * BREATH * live
	var arc := sin(PI * clampf(_pounce_t / POUNCE_TIME, 0.0, 1.0)) * POUNCE_ARC * _pounce
	var shake := sin(t * FLINCH_SHAKE_SPEED) * FLINCH_SHAKE * _flinch
	root.position = Vector3(shake, -CROUCH_DROP * _crouch + arc - DEATH_DROP * death, 0.0)
	root.rotation.x = FLINCH_REAR * _flinch + POUNCE_PITCH * _pounce
	root.rotation.z = DEATH_ROLL * death * death
	var pulse := 1.0 + VENT_PULSE * sin(t * VENT_PULSE_SPEED + phase)
	var glow := lerpf(VENT_DAY, VENT_NIGHT, night) * pulse * (1.0 - death * 0.85)
	if model != null:
		model.set_glow(1.0, glow)
	for m in _vent_mats:
		m.emission_energy_multiplier = glow
	flash_bodies(flash)
