class_name GrazerShape
extends CreatureShape
## Lantern grazer: a small round six-legged herbivore with a glowing lure-like bulb on a stalk over its
## head. Hops along when it walks, dips its head to graze when idle, scurries when it flees.
## Model parts (assets/models/creatures/lantern_grazer.glb, cut from a TRELLIS mesh by
## tools/blender/grazer_parts.py): Body, Head (neck pivot) with a child Stalk (lure stalk + bulb, pivot at
## its base), Tail (pivot at its root, optional), Leg0..N (hip pivots; any number, side from x). The bulb
## glows from the model material's emission texture.

const BODY := Color(0.62, 0.78, 0.7)
const BELLY := Color(0.86, 0.9, 0.78)
const LEG := Color(0.36, 0.48, 0.45)
const BULB := Color(1.0, 0.85, 0.35)
const EYE := Color(0.05, 0.06, 0.08)
const BODY_RADIUS: float = 0.3
const BODY_SCALE := Vector3(0.95, 0.75, 1.25)
const HEAD_RADIUS: float = 0.17
const HEAD_POS := Vector3(0.0, 0.08, -0.38)
const STALK_LEN: float = 0.42
const BULB_RADIUS: float = 0.075
const LEG_LEN: float = 0.3
const LEG_PAIRS: int = 3
const LEG_SPACING: float = 0.2
const LEG_SPEED: float = 11.0
const RUN_MULT: float = 1.9
const LEG_AMP: float = 0.6
const HOP_HEIGHT: float = 0.05
const GRAZE_DIP: float = 0.45
const GRAZE_SPEED: float = 0.7
const BULB_SWAY: float = 0.25
const BULB_DAY: float = 0.8
const BULB_NIGHT: float = 4.5
const POSE_RATE: float = 6.0
const BULB_FLICKER: float = 0.15
const BULB_FLICKER_SPEED: float = 3.0
const TAIL_POS := Vector3(0.0, 0.04, 0.38)
const TAIL_WAG: float = 0.35
const TAIL_WAG_SPEED: float = 2.2
const TAIL_RUN_MULT: float = 2.5
## The imported model is cut from one mesh: its stubby legs and its head swing less, so the cuts stay closed.
const MODEL_LEG_AMP: float = 0.38
const MODEL_GRAZE_DIP: float = 0.3

var _legs: Array[Node3D] = []
var _head: Node3D
var _stalk: Node3D
var _tail: Node3D
var _bulb_mat: StandardMaterial3D
var _dip: float = 0.0


func _bind_model() -> void:
	_head = need("Head")
	_stalk = need("Stalk", _head)
	_tail = need("Tail")
	_legs = model.parts("Leg")
	_setup_leg_phases()


func _setup_leg_phases() -> void:
	# Tripod gait: alternate legs on a side together, opposite to the other side.
	for side in [-1.0, 1.0]:
		var on_side := _legs.filter(func(l: Node3D) -> bool: return signf(l.position.x) == side)
		on_side.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.z < b.position.z)
		for rank in on_side.size():
			(on_side[rank] as Node3D).set_meta("phase", PI * float((rank + (1 if side > 0.0 else 0)) % 2))


func _build() -> void:
	var body_mat := mat(BODY)
	var body := mesh(root, sphere(BODY_RADIUS), body_mat)
	body.scale = BODY_SCALE
	var belly := mesh(root, sphere(BODY_RADIUS * 0.8), mat(BELLY), Vector3(0, -0.07, 0.02))
	belly.scale = Vector3(0.9, 0.6, 1.2)
	_head = pivot(root, HEAD_POS)
	mesh(_head, sphere(HEAD_RADIUS), body_mat, Vector3(0, 0, -0.06))
	var eye_mat := mat(EYE, false, 1.0, false, false)
	for side in [-1.0, 1.0]:
		mesh(_head, sphere(0.035, 6), eye_mat, Vector3(side * 0.09, 0.05, -0.18))
	_stalk = pivot(_head, Vector3(0, HEAD_RADIUS * 0.8, -0.04))
	var stalk_mesh := mesh(_stalk, cylinder(0.012, 0.02, STALK_LEN, 5), mat(LEG), Vector3(0, STALK_LEN * 0.5, 0))
	stalk_mesh.rotation.x = -0.35
	_bulb_mat = mat(BULB, true, BULB_DAY)
	mesh(_stalk, sphere(BULB_RADIUS, 10), _bulb_mat, Vector3(0, STALK_LEN * 0.95, -STALK_LEN * 0.33))
	_tail = pivot(root, TAIL_POS)
	var leg_mat := mat(LEG)
	for pair in LEG_PAIRS:
		for side in [-1.0, 1.0]:
			var lp := pivot(root, Vector3(side * 0.2, -0.08, (float(pair) - 1.0) * LEG_SPACING))
			var leg := mesh(lp, cylinder(0.015, 0.025, LEG_LEN, 5), leg_mat, Vector3(side * 0.06, -LEG_LEN * 0.45, 0))
			leg.rotation.z = side * 0.4
			_legs.append(lp)
	_setup_leg_phases()


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var moving := anim == CreatureAI.Anim.WALK or anim == CreatureAI.Anim.RUN
	var running := anim == CreatureAI.Anim.RUN
	var speed := LEG_SPEED * (RUN_MULT if running else 1.0)
	var leg_amp := MODEL_LEG_AMP if model != null else LEG_AMP
	for lp in _legs:
		var ph: float = lp.get_meta("phase")
		lp.rotation.x = sin(t * speed + ph) * leg_amp if moving else smooth(lp.rotation.x, 0.0, POSE_RATE, delta)
	root.position.y = absf(sin(t * speed * 0.5 + phase)) * HOP_HEIGHT if moving else 0.0
	# Grazing: the head dips to the ground now and then.
	var graze := maxf(0.0, sin(t * GRAZE_SPEED + phase)) if anim == CreatureAI.Anim.IDLE else 0.0
	_dip = smooth(_dip, graze * (MODEL_GRAZE_DIP if model != null else GRAZE_DIP), POSE_RATE, delta)
	_head.rotation.x = -_dip
	_stalk.rotation.x = sin(t * 2.3 + phase) * BULB_SWAY * (1.6 if moving else 1.0)
	_stalk.rotation.z = cos(t * 1.7 + phase) * BULB_SWAY * 0.6
	_tail.rotation.y = sin(t * TAIL_WAG_SPEED * (TAIL_RUN_MULT if running else 1.0) + phase) * TAIL_WAG
	var bulb := lerpf(BULB_DAY, BULB_NIGHT, night) * (1.0 + BULB_FLICKER * sin(t * BULB_FLICKER_SPEED + phase))
	if model != null:
		model.set_glow(1.0, bulb)
	else:
		_bulb_mat.emission_energy_multiplier = bulb
	flash_bodies(flash)
	tip_over(death)
