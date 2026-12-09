class_name SwarmShape
extends CreatureShape
## Glimmer swarm: a cloud of tiny glowing flyers (one MultiMesh, a few triangles each) wheeling like a
## murmuration: every mote follows its own orbit plus a shared rolling wave, the cloud stretches out when it
## travels fast, puffs apart when hit and rains down when it dies. Much brighter at night.

const MOTES: int = 90
const MOTE_RADIUS: float = 0.022
const COLOR := Color(0.45, 1.0, 0.7)
const DAY_ENERGY: float = 1.2
const NIGHT_ENERGY: float = 6.0
const CLOUD_RADIUS: float = 1.3
const CLOUD_HEIGHT: float = 0.6
const WAVE_AMP: float = 0.5
const WAVE_SPEED: float = 0.9
const RUN_STRETCH: float = 1.8
const HIT_SPREAD: float = 1.2
const FALL_DIST: float = 2.0
const STRETCH_RATE: float = 3.0

var _mm: MultiMesh
var _mote_mat: StandardMaterial3D
## Per mote: (orbit speed, radius frac, phase, height frac).
var _params: PackedVector4Array = PackedVector4Array()
var _stretch: float = 1.0


func _build() -> void:
	_mote_mat = mat(COLOR, true, DAY_ENERGY, false, false)
	_mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = sphere(MOTE_RADIUS, 4)
	_mm.instance_count = MOTES
	var rng := RandomNumberGenerator.new()
	rng.seed = int(phase * 1000.0) + 11
	for i in MOTES:
		_params.append(Vector4(rng.randf_range(0.6, 1.8) * (1.0 if rng.randf() < 0.5 else -1.0), sqrt(rng.randf()),
				rng.randf() * TAU, rng.randf_range(-1.0, 1.0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.material_override = _mote_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)


func animate(t: float, anim: int, night: float, flash: float, death: float, delta: float) -> void:
	_stretch = smooth(_stretch, RUN_STRETCH if anim == CreatureAI.Anim.RUN else 1.0, STRETCH_RATE, delta)
	var spread := 1.0 + flash * HIT_SPREAD + death * HIT_SPREAD
	for i in MOTES:
		var q := _params[i]
		var a := t * q.x + q.z
		var r := CLOUD_RADIUS * q.y * spread
		var wave := sin(t * WAVE_SPEED + q.y * 3.0 + phase) * WAVE_AMP
		var pos := Vector3(cos(a) * r, q.w * CLOUD_HEIGHT + wave * q.y, sin(a) * r * _stretch)
		pos.y += sin(t * 2.1 + q.z * 3.0) * 0.12 - death * death * FALL_DIST * (0.5 + 0.5 * q.y)
		_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (1.0 - death * 0.7)), pos))
	var twinkle := 0.85 + 0.15 * sin(t * 7.0 + phase)
	_mote_mat.emission_energy_multiplier = lerpf(DAY_ENERGY, NIGHT_ENERGY, night) * twinkle * (1.0 - death) + flash * FLASH_ENERGY
