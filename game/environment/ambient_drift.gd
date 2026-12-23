class_name AmbientDrift
extends Node3D
## Small things in the air round the camera, in two instanced batches (two draw calls at most): motes
## (spores, ash, rain, static flecks, cave silt: WeatherSpec.Motes, chosen by WeatherView) and a second
## batch that is either a dust devil in the badlands or slanted light shafts in the meadow drizzle.
## Everything moves in the vertex shader; the preset's particle density caps the instance counts.

const VENT_RANGE: float = 14.0
const VENT_CLEAR: float = 18.0
const MOTES: int = 420
const COLUMN: int = 48
## Instances of the mote batch each kind uses at full density (rain needs many thin streaks, spores few).
const KIND_COUNT: PackedInt32Array = [208, 208, 0, 420, 220, 120]
const SHAFTS: int = 7
const SHAFT_KIND: int = 6
const SHAFT_REACH: float = 40.0
const MOTE_REACH: float = 14.0
## Seconds for one kind of mote to fade out before the next fades in.
const FADE_S: float = 1.6
const SITE_STEP: float = 30.0
const DEVIL_AHEAD: float = 12.0
const DEVIL_SIDE: float = 3.2

## Brightness of the light shafts (WeatherView).
var shafts: float = 0.0
var _env: GameEnvironment
var _world: World
var _motes: MultiMeshInstance3D
var _column: MultiMeshInstance3D
var _last := Vector3.INF
var _wait := 0.0
var _site := Vector3.INF
var _kind: int = 0
var _want_kind: int = 0
var _share: float = 0.0
var _want_share: float = 0.0
var _shown_share: float = -1.0


func setup(env: GameEnvironment) -> void:
	_env = env
	_world = World.of(env)
	_motes = _batch(MOTES, WeatherSpec.Motes.SPORES, MOTE_REACH)
	_column = _batch(COLUMN, WeatherSpec.Motes.VORTEX, SHAFT_REACH)


func _batch(count: int, kind: int, reach: float) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://game/environment/shaders/ambient_drift.gdshader")
	mat.set_shader_parameter("kind", kind)
	var quad := QuadMesh.new()
	quad.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 724 + kind
	for i in count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(-Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	node.visible = false
	add_child(node)
	return node


## Ask for `share` (0..1) of the motes of `kind`; a different kind waits for the old one to fade.
func want(kind: int, share: float) -> void:
	_want_kind = kind
	_want_share = clampf(share, 0.0, 1.0)


func get_kind() -> int:
	return _kind


func get_share() -> float:
	return _share


static func _mat(node: MultiMeshInstance3D) -> ShaderMaterial:
	return node.multimesh.mesh.surface_get_material(0) as ShaderMaterial


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _env == null:
		return
	_fade(delta)
	var p := cam.global_position
	if _motes.visible:
		_motes.global_position = p
	_wait -= delta
	if _wait > 0 and p.distance_squared_to(_last) < 16:
		return
	_last = p
	_wait = .32
	_place_column(cam, p)


func _fade(delta: float) -> void:
	var goal := _want_share if _kind == _want_kind else 0.0
	_share = move_toward(_share, goal, delta / FADE_S)
	if _share <= 0.0 and _kind != _want_kind:
		_kind = _want_kind
		_mat(_motes).set_shader_parameter("kind", _kind)
	if is_equal_approx(_share, _shown_share):
		return
	_shown_share = _share
	var n := roundi(_env.get_particle_density() * KIND_COUNT[_kind] * smoothstep(0.0, 0.5, _share))
	_motes.visible = n > 0
	_motes.multimesh.visible_instance_count = n
	_mat(_motes).set_shader_parameter("fade", smoothstep(0.0, 1.0, _share))


## The second batch: light shafts while they shine, else a dust devil in the open badlands.
func _place_column(cam: Camera3D, p: Vector3) -> void:
	var density := _env.get_particle_density()
	var mat := _mat(_column)
	var sun := _env.get_sun_direction()
	var glow := shafts * smoothstep(0.08, 0.35, sun.y)
	if glow > 0.02 and density > 0.0 and not _world.is_sheltered(p):
		_column.visible = true
		_column.global_position = p
		_column.multimesh.visible_instance_count = maxi(2, roundi(SHAFTS * density))
		mat.set_shader_parameter("kind", SHAFT_KIND)
		mat.set_shader_parameter("fade", glow)
		mat.set_shader_parameter("axis", sun)
		_site = Vector3.INF
		return
	_column.visible = false
	if density <= 0.0 or _kind != WeatherSpec.Motes.ASH or _share <= 0.0 or _env.is_near_vent(p, VENT_CLEAR):
		return
	if _site.distance_squared_to(p) > SITE_STEP * SITE_STEP:
		_site = p
		var v := p - cam.global_basis.z * DEVIL_AHEAD + cam.global_basis.x * DEVIL_SIDE
		v.y = _env.get_height(v.x, v.z) - .18
		_column.global_position = v
	var at := _column.global_position
	_column.visible = _env.get_biome_id(at.x, at.z) == "badlands" and not _world.is_sheltered(at + Vector3.UP)
	_column.multimesh.visible_instance_count = roundi(density * COLUMN)
	mat.set_shader_parameter("kind", WeatherSpec.Motes.VORTEX)
	mat.set_shader_parameter("fade", 1.0)
