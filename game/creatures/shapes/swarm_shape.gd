class_name SwarmShape
extends CreatureShape
## Glimmer swarm: a cloud of tiny glowing flyers wheeling like a murmuration: every mote follows its own
## orbit plus a shared rolling wave, the cloud stretches out when it travels fast, puffs apart when hit and
## rains down when it dies. Much brighter at night. No model: one MultiMesh of camera-facing quads drawn
## with swarm_mote.gdshader (additive, on-screen size clamped so it reads at a distance at dusk and the
## overdraw stays bounded up close).

const MOTE_SHADER := "res://game/creatures/shaders/swarm_mote.gdshader"
const MOTES: int = 90
## World size of a mote (m); the shader keeps it between MIN_PIXELS and MAX_PIXELS on screen.
const MOTE_SIZE: float = 0.1
const MIN_PIXELS: float = 3.0
const MAX_PIXELS: float = 22.0
const COLOR := Color(0.45, 1.0, 0.7)
## A few motes are warmer / bluer, and dimmer or brighter.
const HUE_SPREAD := Color(0.35, 0.15, 0.3)
const BRIGHT_MIN: float = 0.55
const DAY_ENERGY: float = 1.0
## Dusk: night is fractional (CreatureVisuals passes the twilight ramp), so motes brighten as the sun sets.
const NIGHT_ENERGY: float = 3.0
const CLOUD_RADIUS: float = 1.3
const CLOUD_HEIGHT: float = 0.6
const WAVE_AMP: float = 0.5
const WAVE_SPEED: float = 0.9
const RUN_STRETCH: float = 1.8
const HIT_SPREAD: float = 1.2
const FALL_DIST: float = 2.0
const STRETCH_RATE: float = 3.0
## Culling box half-size (m): the cloud plus a hit puff / run stretch.
const CULL_EXTENT: float = 4.0

var _mm: MultiMesh
var _mote_mat: ShaderMaterial
## Per mote: (orbit speed, radius frac, phase, height frac).
var _params: PackedVector4Array = PackedVector4Array()
var _stretch: float = 1.0


func _build() -> void:
	_mote_mat = ShaderMaterial.new()
	_mote_mat.shader = load(MOTE_SHADER) as Shader
	_mote_mat.set_shader_parameter("tint", COLOR)
	_mote_mat.set_shader_parameter("world_size", MOTE_SIZE)
	_mote_mat.set_shader_parameter("min_pixels", MIN_PIXELS)
	_mote_mat.set_shader_parameter("max_pixels", MAX_PIXELS)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_mm.mesh = quad
	_mm.instance_count = MOTES
	var rng := RandomNumberGenerator.new()
	rng.seed = int(phase * 1000.0) + 11
	for i in MOTES:
		_params.append(Vector4(rng.randf_range(0.6, 1.8) * (1.0 if rng.randf() < 0.5 else -1.0), sqrt(rng.randf()),
				rng.randf() * TAU, rng.randf_range(-1.0, 1.0)))
		var hue := Color(1.0 + HUE_SPREAD.r * rng.randf_range(-1.0, 1.0), 1.0, 1.0 + HUE_SPREAD.b * rng.randf_range(-1.0, 1.0))
		_mm.set_instance_color(i, Color(hue, rng.randf_range(BRIGHT_MIN, 1.0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.material_override = _mote_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(-Vector3.ONE * CULL_EXTENT, Vector3.ONE * CULL_EXTENT * 2.0)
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
	_mote_mat.set_shader_parameter("energy", lerpf(DAY_ENERGY, NIGHT_ENERGY, night) * (1.0 - death) + flash * FLASH_ENERGY)


## The motes' material (tests).
func get_mote_material() -> ShaderMaterial:
	return _mote_mat
