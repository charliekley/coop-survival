class_name MantisShape
extends CreatureShape
## Spire mantis: hidden, it is a pale tapering rock spire with its scythe arms and legs folded flat against
## it. On EMERGE it leans forward, splays its legs, raises the scythes and its eyes light up; ATTACK is a
## fast downward slash. Root origin is the body centre (hover = half its height).
## Model parts (assets/models/creatures/spire_mantis.glb): Body (the folded body, pivot on the ground; the
## Blender script reuses the badlands rock spire mesh so a hidden mantis is the same rock as the spires
## around it) with children Head, Arm0/Arm1 (shoulders, side from x; the upper arm hangs down at rest)
## each with a child Arm<i>_Blade (elbow; the scythe points up at rest), Leg0..3 (hips; side from x,
## front when z < 0); Rubble (static).

const STONE := Color(0.76, 0.71, 0.63)
const STONE_DARK := Color(0.6, 0.55, 0.48)
const EYE := Color(1.0, 0.2, 0.1)
const BLADE := Color(0.32, 0.27, 0.24)
const HALF_HEIGHT: float = 1.6
const SPIRE_HEIGHT: float = 2.6
const SPIRE_BOTTOM: float = 0.42
const SPIRE_TOP: float = 0.1
const NECK_HEIGHT: float = 0.6
const HEAD_SIZE := Vector3(0.22, 0.2, 0.34)
const SHOULDER := Vector3(0.16, 2.45, -0.12)
const UPPER_ARM: float = 0.95
const SCYTHE: float = 0.9
const LEG_LEN: float = 1.3
const LEG_POS: Array[Vector3] = [Vector3(0.25, 0.5, -0.25), Vector3(-0.25, 0.5, -0.25), Vector3(0.25, 0.5, 0.25), Vector3(-0.25, 0.5, 0.25)]
const LEAN: float = 0.38
const RUN_LEAN: float = 0.6
const ARM_RAISED: float = 1.95
## Raised arms open out sideways so the scythes frame the body.
const ARM_SPREAD: float = 0.45
const ARM_STRIKE: float = 0.55
const ELBOW_FOLDED: float = 2.95
const ELBOW_RAISED: float = 2.3
const ELBOW_STRIKE: float = 0.9
const LEG_SPLAY: float = 0.75
const LEG_STRIDE: float = 0.45
const LEG_SPEED: float = 7.0
const UNFOLD_RATE: float = 7.0
const STRIKE_RATE: float = 22.0
const SWAY: float = 0.04
const EYE_ENERGY: float = 6.0

var _body: Node3D
var _head: Node3D
var _arms: Array[Node3D] = []
var _elbows: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _eye_mat: StandardMaterial3D
var _unfold: float = 0.0
var _strike: float = 0.0


func _bind_model() -> void:
	_body = need("Body")
	_head = need("Head", _body)
	_arms = model.parts("Arm")
	for i in _arms.size():
		_arms[i].set_meta("side", signf(_arms[i].position.x))
		_elbows.append(need("Arm%d_Blade" % i, _arms[i]))
	_legs = model.parts("Leg")
	for lp in _legs:
		lp.set_meta("side", signf(lp.position.x))
		lp.set_meta("front", lp.position.z < 0.0)


func _build() -> void:
	var stone := mat(STONE)
	var dark := mat(STONE_DARK)
	# Loose rocks at its feet sell the disguise.
	for i in 3:
		var a := phase + float(i) * 2.1
		var rock := mesh(root, sphere(0.22 + 0.06 * float(i), 6), dark, Vector3(cos(a) * 0.55, -HALF_HEIGHT + 0.1, sin(a) * 0.55))
		rock.scale = Vector3(1.0, 0.6, 0.8)
	_body = pivot(root, Vector3(0, -HALF_HEIGHT, 0))
	mesh(_body, cylinder(SPIRE_TOP * 1.6, SPIRE_BOTTOM, SPIRE_HEIGHT, 7), stone, Vector3(0, SPIRE_HEIGHT * 0.5, 0))
	mesh(_body, cylinder(SPIRE_TOP, SPIRE_TOP * 1.6, NECK_HEIGHT, 6), stone, Vector3(0, SPIRE_HEIGHT + NECK_HEIGHT * 0.5, 0))
	_head = pivot(_body, Vector3(0, SPIRE_HEIGHT + NECK_HEIGHT, 0))
	var head := mesh(_head, box(HEAD_SIZE), stone, Vector3(0, 0.05, -0.1))
	head.rotation.x = 0.5
	_eye_mat = mat(EYE, true, 0.0)
	for side in [-1.0, 1.0]:
		mesh(_head, sphere(0.04, 6), _eye_mat, Vector3(side * 0.1, 0.1, -0.2))
	for side in [-1.0, 1.0]:
		var shoulder := pivot(_body, Vector3(side * SHOULDER.x, SHOULDER.y, SHOULDER.z))
		mesh(shoulder, box(Vector3(0.11, UPPER_ARM, 0.11)), stone, Vector3(0, -UPPER_ARM * 0.5, 0))
		shoulder.set_meta("side", side)
		var elbow := pivot(shoulder, Vector3(0, -UPPER_ARM, 0))
		var blade := mesh(elbow, box(Vector3(0.05, SCYTHE, 0.2)), mat(BLADE), Vector3(0, SCYTHE * 0.5, -0.05))
		blade.rotation.x = 0.12
		_arms.append(shoulder)
		_elbows.append(elbow)
	for lp_pos in LEG_POS:
		var lp := pivot(_body, lp_pos)
		mesh(lp, cylinder(0.025, 0.05, LEG_LEN, 5), stone, Vector3(0, -LEG_LEN * 0.4, 0))
		lp.set_meta("side", signf(lp_pos.x))
		lp.set_meta("front", lp_pos.z < 0.0)
		_legs.append(lp)


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var hidden := anim == CreatureAI.Anim.HIDDEN
	_unfold = smooth(_unfold, 0.0 if hidden else 1.0, UNFOLD_RATE, delta)
	_strike = smooth(_strike, 1.0 if anim == CreatureAI.Anim.ATTACK else 0.0, STRIKE_RATE, delta)
	var running := anim == CreatureAI.Anim.RUN or anim == CreatureAI.Anim.WALK
	var lean := lerpf(LEAN, RUN_LEAN, 1.0 if running else 0.0) * _unfold
	_body.rotation.x = -lean + sin(t * 0.8 + phase) * SWAY * _unfold
	_head.rotation.x = lean * 0.6
	_head.rotation.y = sin(t * 0.6 + phase) * 0.5 * _unfold
	var arm := lerpf(lerpf(0.0, ARM_RAISED, _unfold), ARM_STRIKE, _strike)
	var elbow := lerpf(lerpf(ELBOW_FOLDED, ELBOW_RAISED, _unfold), ELBOW_STRIKE, _strike)
	for i in _arms.size():
		_arms[i].rotation.x = arm + sin(t * 3.0 + float(i)) * 0.05 * _unfold
		_arms[i].rotation.z = float(_arms[i].get_meta("side")) * ARM_SPREAD * _unfold
		_elbows[i].rotation.x = elbow
	for lp in _legs:
		var side: float = lp.get_meta("side")
		var front: bool = lp.get_meta("front")
		var stride := sin(t * LEG_SPEED + (0.0 if front == (side > 0.0) else PI)) * LEG_STRIDE if running else 0.0
		lp.rotation.z = side * LEG_SPLAY * _unfold
		lp.rotation.x = stride + (0.25 if front else -0.25) * _unfold
	var eyes := EYE_ENERGY * _unfold * (1.0 + night)
	if model != null:
		model.set_glow(1.0, eyes)
	else:
		_eye_mat.emission_energy_multiplier = eyes
	flash_bodies(flash)
	tip_over(death)


## 0 folded (a rock) .. 1 unfolded (tests).
func get_unfold() -> float:
	return _unfold


## Current scythe arm angle (tests).
func get_arm_angle() -> float:
	return _arms[0].rotation.x if not _arms.is_empty() else 0.0
