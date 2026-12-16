class_name DrifterShape
extends CreatureShape
## Drifter: a translucent, gas-filled floater (half jellyfish, half manatee) with glowing organs, side
## flippers, a tail fluke and trailing feeding tendrils. Bobs, paddles slowly, trails its tendrils when it
## moves and swims hard when it flees. Soft pink/violet glow, much brighter at night.
## Model parts (assets/models/creatures/drifter.glb): Bell_Clear (translucent bladder), Core (organs),
## Fin0/Fin1 (flippers, pivot at the body; side from x), Tail (fluke), Tendril<i> with child Tendril<i>_Tip.

const BODY := Color(0.95, 0.55, 0.9, 0.45)
const GLOW := Color(1.0, 0.55, 0.95)
const RIBBON := Color(0.85, 0.6, 1.0, 0.55)
const BODY_RADIUS: float = 0.5
const BODY_SQUASH: float = 0.85
const TENTACLES: int = 6
const TENTACLE_RING: float = 0.28
const RIBBON_LEN: float = 0.9
const RIBBON_SIZE := Vector3(0.08, 0.9, 0.015)
const BOB_AMP: float = 0.08
const BOB_SPEED: float = 1.6
const SWAY_SPEED: float = 2.2
const SWAY_AMP: float = 0.3
const MOVE_SWAY: float = 1.5
## Tendrils swing back (radians) when it swims, more when it flees.
const TRAIL_WALK: float = 0.35
const TRAIL_RUN: float = 0.75
const FIN_SPEED: float = 1.8
const FIN_RUN_MULT: float = 2.6
const FIN_WALK_MULT: float = 1.4
## Phase offset between neighbouring tendrils, and between the flippers' stroke and the tail's.
const TENDRIL_PHASE_STEP: float = 1.1
const TAIL_LAG: float = 0.8
const FIN_AMP: float = 0.3
const TAIL_AMP: float = 0.3
const PULSE_AMP: float = 0.035
const PULSE_SPEED: float = 1.1
const POSE_RATE: float = 3.0
const DAY_GLOW: float = 0.35
const NIGHT_GLOW: float = 3.5
const CLEAR_OPACITY: float = 0.32
## The imported model's tendrils are many thin strands cut from one mesh: they swing less, and the
## bladder pulses less, so the cuts stay closed.
const MODEL_TENDRIL_MOTION: float = 0.55
const MODEL_PULSE: float = 0.4

var _tendrils: Array[Node3D] = []
var _tips: Array[Node3D] = []
var _fins: Array[Node3D] = []
var _tail: Node3D
var _bell: Node3D
var _core: Node3D
var _glow_mats: Array[StandardMaterial3D] = []
var _trail: float = 0.0
var _swim: float = 0.0


func _bind_model() -> void:
	_bell = need("Bell" + CreatureModel.CLEAR_SUFFIX)
	_core = need("Core")
	_tail = need("Tail")
	_fins = model.parts("Fin")
	_tendrils = model.parts("Tendril")
	for i in _tendrils.size():
		_tips.append(need("Tendril%d_Tip" % i, _tendrils[i]))


func _build() -> void:
	var body_mat := mat(BODY, true, DAY_GLOW, true, false)
	body_mat.emission = GLOW
	_glow_mats.append(body_mat)
	_bell = mesh(root, sphere(BODY_RADIUS), body_mat)
	_bell.scale = Vector3(1.0, BODY_SQUASH, 1.0)
	_core = pivot(root, Vector3.ZERO)
	_tail = pivot(root, Vector3(0, 0, BODY_RADIUS))
	var ribbon_mat := mat(RIBBON, true, DAY_GLOW, true, false)
	_glow_mats.append(ribbon_mat)
	for i in TENTACLES:
		var a := TAU * float(i) / float(TENTACLES)
		var tp := pivot(root, Vector3(cos(a) * TENTACLE_RING, -BODY_RADIUS * 0.6, sin(a) * TENTACLE_RING))
		mesh(tp, box(RIBBON_SIZE), ribbon_mat, Vector3(0, -RIBBON_LEN * 0.5, 0))
		var tip := pivot(tp, Vector3(0, -RIBBON_LEN, 0))
		mesh(tip, box(RIBBON_SIZE * Vector3(0.75, 0.6, 0.8)), ribbon_mat, Vector3(0, -RIBBON_LEN * 0.3, 0))
		_tendrils.append(tp)
		_tips.append(tip)


var _tuck := 0.0


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var running := anim == CreatureAI.Anim.RUN
	var moving := running or anim == CreatureAI.Anim.WALK
	_trail = smooth(_trail, TRAIL_RUN if running else (TRAIL_WALK if moving else 0.0), POSE_RATE, delta)
	_swim = smooth(_swim, FIN_RUN_MULT if running else (FIN_WALK_MULT if moving else 1.0), POSE_RATE, delta)
	_tuck = smooth(_tuck,float(anim==CreatureAI.Anim.SLEEP),3.,delta)
	root.position.y = sin(t * BOB_SPEED + phase) * BOB_AMP*(1.-.75*_tuck)-.45*_tuck
	root.rotation.x = smooth(root.rotation.x,.19 if anim==CreatureAI.Anim.ALERT else 0.,5.,delta)
	var motion := MODEL_TENDRIL_MOTION if model != null else 1.0
	var sway := SWAY_AMP * (MOVE_SWAY if moving else 1.0) * (1.0 - death) * motion
	var trail := _trail * motion
	for i in _tendrils.size():
		var ph := phase + float(i) * TENDRIL_PHASE_STEP
		var tp := _tendrils[i]
		tp.rotation.z = sin(t * SWAY_SPEED + ph) * sway
		# Negative pitch swings the tendril toward +Z: behind the body.
		tp.rotation.x = cos(t * SWAY_SPEED * 0.8 + ph) * sway * 0.6 - trail
		_tips[i].rotation.z = sin(t * SWAY_SPEED * 1.3 + ph + 0.7) * sway
		_tips[i].rotation.x = -trail * 0.6 + sin(t * SWAY_SPEED * 1.1 + ph) * sway * 0.5
	var fin_ph := t * FIN_SPEED * _swim + phase
	for f in _fins:
		f.rotation.z = signf(f.position.x) * sin(fin_ph) * FIN_AMP * (1.0 - death)*(1.-.84*_tuck)+signf(f.position.x)*.56*_tuck
	_tail.rotation.x = sin(fin_ph - TAIL_LAG) * TAIL_AMP * (1.0 - death)
	var pulse := 1.0 + sin(t * PULSE_SPEED + phase) * PULSE_AMP * (MODEL_PULSE if model != null else 1.0)
	_core.scale = Vector3.ONE * pulse
	if model != null:
		_bell.scale = Vector3(pulse, 1.0 / pulse, pulse)
		model_glow(night, DAY_GLOW, NIGHT_GLOW)
		model.set_clear_opacity(CLEAR_OPACITY * (1.0 - death))
	else:
		for m in _glow_mats:
			m.emission_energy_multiplier = lerpf(DAY_GLOW, NIGHT_GLOW, night) + flash * FLASH_ENERGY
	flash_bodies(flash)
	tip_over(death)
