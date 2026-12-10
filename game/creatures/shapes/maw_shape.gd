class_name MawShape
extends CreatureShape
## Burrow maw: buried, only a low sand mound and a ring of twitching feelers show. EMERGE shakes the ground
## and splays the feelers; ATTACK erupts a huge round toothed mouth straight up; afterwards it stays half
## out (exposed, hittable) until it sinks back. Root origin is at ground level (hover 0).
## Model parts (assets/models/creatures/burrow_maw.glb): Mound (sand ring over the burrow), Feeler0..8
## (base pivots; each keeps the yaw that points its local +X away from the centre), Tube (the body, pivot
## at the mouth's rim centre, hanging below) with a child Teeth (pivot at the rim centre).

const SAND := Color(0.62, 0.5, 0.36)
const HIDE := Color(0.4, 0.3, 0.26)
const FEELER := Color(0.82, 0.62, 0.52)
const GUMS := Color(0.55, 0.12, 0.16)
const TOOTH := Color(0.92, 0.88, 0.76)
const FEELERS: int = 9
const FEELER_RING: float = 0.85
const FEELER_LEN: float = 0.65
const MOUND_RADIUS: float = 1.4
const MOUTH_RADIUS: float = 1.0
const TUBE_LEN: float = 3.0
const TEETH: int = 12
const TOOTH_LEN: float = 0.6
const BANDS: int = 3
const BAND := Color(0.3, 0.2, 0.18)
## Forward tilt of the erupted mouth (toward the victim in front).
const ERUPT_TILT: float = 0.45
## Tube top height when buried / erupted / lingering exposed.
const RISE_HIDDEN: float = -0.6
const RISE_ERUPT: float = 2.2
const RISE_EXPOSED: float = 1.1
const RISE_TELL: float = 0.05
const RISE_RATE: float = 14.0
const SINK_RATE: float = 2.5
const TELL_SHAKE: float = 0.06
const FEELER_SWAY: float = 0.25
const FEELER_SPLAY: float = 0.9
const FEELER_PHASE_STEP: float = 1.2
const GLOW_DAY: float = 0.0
const GLOW_NIGHT: float = 1.6

var _tube: Node3D
var _feelers: Array[Node3D] = []
var _teeth: Node3D
var _mound: Node3D
var _rise: float = RISE_HIDDEN
var _splay: float = 0.0


func _bind_model() -> void:
	_mound = need("Mound")
	_tube = need("Tube")
	_teeth = need("Teeth", _tube)
	_feelers = model.parts("Feeler")
	for i in _feelers.size():
		_feelers[i].set_meta("phase", float(i) * FEELER_PHASE_STEP + phase)


func _build() -> void:
	_mound = mesh(root, cylinder(MOUND_RADIUS * 0.7, MOUND_RADIUS, 0.25, 10), mat(SAND), Vector3(0, 0.05, 0))
	var feeler_mat := mat(FEELER)
	for i in FEELERS:
		var a := TAU * float(i) / float(FEELERS)
		var fp := pivot(root, Vector3(cos(a) * FEELER_RING, 0.1, sin(a) * FEELER_RING))
		fp.rotation.y = -a
		mesh(fp, cylinder(0.008, 0.035, FEELER_LEN, 4), feeler_mat, Vector3(0, FEELER_LEN * 0.5, 0))
		fp.set_meta("phase", a * 1.7 + phase)
		_feelers.append(fp)
	_tube = pivot(root, Vector3(0, RISE_HIDDEN, 0))
	mesh(_tube, cylinder(MOUTH_RADIUS, MOUTH_RADIUS * 1.15, TUBE_LEN, 12), mat(HIDE), Vector3(0, -TUBE_LEN * 0.5, 0))
	mesh(_tube, cylinder(MOUTH_RADIUS * 0.85, MOUTH_RADIUS * 0.85, 0.05, 12), mat(GUMS), Vector3(0, 0.01, 0))
	var band_mat := mat(BAND)
	for i in BANDS:
		var band := TorusMesh.new()
		band.inner_radius = MOUTH_RADIUS * 0.98
		band.outer_radius = MOUTH_RADIUS * 1.18
		band.rings = 12
		band.ring_segments = 6
		mesh(_tube, band, band_mat, Vector3(0, -0.35 - float(i) * 0.7, 0))
	_teeth = pivot(_tube, Vector3.ZERO)
	var tooth_mat := mat(TOOTH)
	for i in TEETH:
		var a := TAU * float(i) / float(TEETH)
		var tp := pivot(_teeth, Vector3(cos(a) * MOUTH_RADIUS * 0.88, 0.0, sin(a) * MOUTH_RADIUS * 0.88))
		tp.rotation.y = -a
		var tooth := mesh(tp, cylinder(0.0, 0.1, TOOTH_LEN, 4), tooth_mat, Vector3(-TOOTH_LEN * 0.25, TOOTH_LEN * 0.4, 0))
		tooth.rotation.z = 0.6


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	var target := RISE_EXPOSED
	var rate := SINK_RATE
	match anim:
		CreatureAI.Anim.HIDDEN:
			target = RISE_HIDDEN
		CreatureAI.Anim.EMERGE:
			target = RISE_TELL
			rate = RISE_RATE
		CreatureAI.Anim.ATTACK:
			target = RISE_ERUPT
			rate = RISE_RATE
		CreatureAI.Anim.DEAD:
			target = RISE_EXPOSED * 0.3
	_rise = smooth(_rise, target, rate, delta)
	var tell := anim == CreatureAI.Anim.EMERGE
	_tube.position = Vector3(sin(t * 47.0) * TELL_SHAKE if tell else 0.0, _rise, cos(t * 41.0) * TELL_SHAKE if tell else 0.0)
	_tube.rotation.x = -ERUPT_TILT * clampf(_rise / RISE_ERUPT, 0.0, 1.0)
	_mound.position.y = 0.05 + (sin(t * 53.0) * TELL_SHAKE if tell else 0.0)
	# The teeth fold in as it bites.
	_teeth.scale = Vector3.ONE * (0.75 if anim == CreatureAI.Anim.ATTACK else 1.0)
	_splay = smooth(_splay, 0.0 if anim == CreatureAI.Anim.HIDDEN else FEELER_SPLAY, RISE_RATE * 0.5, delta)
	for fp in _feelers:
		var ph: float = fp.get_meta("phase")
		fp.rotation.z = sin(t * 2.4 + ph) * FEELER_SWAY + _splay
		fp.rotation.x = cos(t * 1.9 + ph) * FEELER_SWAY
	model_glow(night, GLOW_DAY, GLOW_NIGHT)
	flash_bodies(flash)
	if death > 0.0:
		root.scale = Vector3.ONE * maxf(0.05, 1.0 - death)


## Height of the mouth's rim above the ground (tests).
func get_rise() -> float:
	return _rise
