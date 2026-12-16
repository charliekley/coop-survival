extends Node3D
## Two instanced batches. Only the vortex needs a ground sample, once per site.
var _env: GameEnvironment
var _world: World
var _motes: MultiMeshInstance3D
var _vortex: MultiMeshInstance3D
var _last := Vector3.INF
var _wait := 0.0
var _site := Vector3.INF


func setup(env: GameEnvironment) -> void:
	_env = env
	_world = World.of(env)
	_motes = _batch(208,0)
	_vortex = _batch(48,2)


func _batch(count: int, kind: int) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://game/environment/shaders/ambient_drift.gdshader")
	mat.set_shader_parameter("kind",kind)
	var quad := QuadMesh.new()
	quad.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 724+kind
	for i in count:
		batch.set_instance_transform(i,Transform3D.IDENTITY)
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-14,-14,-14),Vector3.ONE*28)
	node.visible = false
	add_child(node)
	return node


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var p := cam.global_position
	_wait -= delta
	if _wait>0 and p.distance_squared_to(_last)<16:
		return
	_last = p
	_wait = .32
	var density := clampf(_env._particle_density,0,1)
	var biome := _env.get_biome_id(p.x,p.z)
	var grove := biome == "grove"
	var ash := biome == "badlands" or _env.is_near_vent(p,14)
	_motes.visible = density>0 and (grove or ash) and (_world == null or not _world.is_sheltered(p))
	_vortex.visible = _motes.visible and not grove and not _env.is_near_vent(p,18)
	if not _motes.visible:
		return
	_motes.global_position = p
	_motes.multimesh.visible_instance_count = roundi(density*_motes.multimesh.instance_count)
	(_motes.multimesh.mesh.material as ShaderMaterial).set_shader_parameter("kind",0 if grove else 1)
	if not _vortex.visible:
		return
	if _site.distance_squared_to(p)>900:
		_site = p
		var v := p-cam.global_basis.z*12+cam.global_basis.x*3.2
		v.y = _env.get_height(v.x,v.z)-.18
		_vortex.global_position = v
	var at := _vortex.global_position
	_vortex.visible = _env.get_biome_id(at.x,at.z)=="badlands" and (_world == null or not _world.is_sheltered(at+Vector3.UP))
	_vortex.multimesh.visible_instance_count = roundi(density*_vortex.multimesh.instance_count)
