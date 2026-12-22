class_name ChangesView
extends Node3D
## Draws what WorldChanges decided: the school of lights and the tracks at the glowing pool, the balance posts
## and the motes of warm air at the stone ring. Solids on every peer, the rest only with visuals.

const SCHOOL_SHADER := "res://game/environment/shaders/pool_school.gdshader"
const SCHOOL_SIZE := 32
const SCHOOL_LIFT := 0.05
const SHORE := 11.3
const STRIDE := 0.62
const BEND := 0.16
## Half width of the trodden path (m).
const TREAD := 0.75
const PIVOT := 1.12
## Beams are only moved while the camera is this near (m).
const NEAR := 70.0
const DEAD_TILT := 13.0
const DEAD_SEAM := 0.88
const MOTES := 26

var service: WorldChanges
var _pool: Node3D
var _school_mat: ShaderMaterial
var _tracks: Node3D
var _trodden := PackedVector3Array()
var _ring: Node3D
var _beams: Array[MeshInstance3D] = []
var _posts_built := 0
var _dead_mat: ShaderMaterial
var _motes: GPUParticles3D


func setup(p_service: WorldChanges) -> void:
	service = p_service
	set_process(service.world.wants_visuals())
	if service.world.wants_visuals():
		service.world.environment.night_glow_changed.connect(_on_night)


func refresh() -> void:
	if service == null or not is_inside_tree():
		return
	_refresh_pool()
	_refresh_ring()


# --- The pool -------------------------------------------------------------------------------------------------

func _refresh_pool() -> void:
	if not service.world.wants_visuals():
		return
	var lit := service.pool != WorldChanges.Stage.ASLEEP
	if lit and _pool == null:
		_build_school()
	if _pool != null:
		_on_night(service.world.environment.get_night_glow())
	var trail := service.pool == WorldChanges.Stage.AWAKE and service.nest.is_finite()
	if trail == is_instance_valid(_tracks):
		return
	if not trail:
		_tracks.queue_free()
		_tracks = null
		_tread(false)
		return
	_tracks = Node3D.new()
	_tracks.name = "Trail"
	add_child(_tracks)
	for lane: float in [-0.42, 0.42]:
		StorySites.tracks(service.world, _tracks, "PrintSix", _trail(lane), 0.0, 1.35)
	_tread(true)


## Grass stays down where the family walks to the water every day.
func _tread(on: bool) -> void:
	var grass := service.world.environment.get_grass()
	if grass == null:
		return
	if on:
		var path := _trail(0.0)
		for i in range(0, path.size(), 2):
			_trodden.append(path[i])
	for p: Vector3 in _trodden:
		if on:
			grass.clear_spot(p.x, p.z, TREAD)
		else:
			grass.restore_spot(p.x, p.z)
	if not on:
		_trodden.clear()


## From the water's edge to the nest, a lazy S.
func _trail(lane: float) -> PackedVector3Array:
	var pool := service.world.environment.get_poi("glow_pool")
	var dir := Vector3(service.nest.x - pool.x, 0, service.nest.z - pool.z)
	var length := dir.length()
	dir = dir / maxf(length, 0.01)
	var side := Vector3(-dir.z, 0, dir.x)
	var out := PackedVector3Array()
	var d := SHORE + absf(lane) * 0.5 * float(lane > 0.0)
	while d < length - 1.6:
		var k := (d - SHORE) / maxf(length - SHORE, 0.01)
		out.append(pool + dir * d + side * (lane * (1.0 + 0.35 * sin(d * 0.7)) + sin(k * TAU) * (length - SHORE) * BEND))
		d += STRIDE
	return out


func _build_school() -> void:
	var env := service.world.environment
	var spec := env.get_landmark_spec("glow_pool")
	if spec == null:
		return
	var at := env.get_poi("glow_pool")
	_pool = Node3D.new()
	_pool.name = "School"
	_pool.position = Vector3(at.x, env.get_height(at.x, at.z) + spec.water_level + SCHOOL_LIFT, at.z)
	add_child(_pool)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([env.world_seed, "school"])
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = SCHOOL_SIZE
	for i in SCHOOL_SIZE:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		# One big one in front, the rest strung out behind it.
		var first := i == 0
		var behind := 0.0 if first else 0.04 + 0.42 * pow(rng.randf(), 1.4)
		mm.set_instance_custom_data(i, Color(7.2 if first else rng.randf_range(5.6, 8.2), 1.0 - behind,
			2.6 if first else rng.randf_range(0.9, 1.6), 1.0 if first else rng.randf_range(0.55, 0.9)))
	mm.custom_aabb = AABB(Vector3(-spec.water_radius, -0.5, -spec.water_radius), Vector3(spec.water_radius * 2.0, 1.0, spec.water_radius * 2.0))
	_school_mat = ShaderMaterial.new()
	_school_mat.shader = load(SCHOOL_SHADER) as Shader
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _school_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 120.0
	_pool.add_child(mmi)


func _on_night(amount: float) -> void:
	if not is_instance_valid(_pool):
		return
	_pool.visible = amount > 0.02 and service.pool != WorldChanges.Stage.ASLEEP
	_school_mat.set_shader_parameter("night", amount)


# --- The ring ----------------------------------------------------------------------------------------------------

func _refresh_ring() -> void:
	if maxi(0, service.posts) != _posts_built:
		_build_posts()
	if not service.world.wants_visuals():
		return
	if _dead_mat == null:
		_dead_mat = PropModel.material(StorySites.SCORCH, false).duplicate() as ShaderMaterial
		_dead_mat.set_shader_parameter("dead", DEAD_SEAM)
	var mat := _dead_mat if service.ring == WorldChanges.Stage.ASLEEP else PropModel.material(StorySites.SCORCH)
	if is_instance_valid(_ring):
		for m: Node in _ring.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).material_override = mat
	var airy := service.ring == WorldChanges.Stage.AWAKE
	if airy and _motes == null:
		_motes = _make_motes()
		add_child(_motes)
		_motes.global_position = service.world.environment.get_poi("ruin_ring") + Vector3.UP * 0.8
	if _motes != null:
		_motes.visible = airy
		_motes.emitting = airy


func _build_posts() -> void:
	_posts_built = maxi(0, service.posts)
	_beams.clear()
	if is_instance_valid(_ring):
		_ring.queue_free()
	_ring = null
	if service.posts <= 0:
		return
	_ring = Node3D.new()
	add_child(_ring)
	var c := service.world.environment.get_poi("ruin_ring")
	for i in service.config.posts:
		if not service.posts & (1 << i):
			continue
		var site := StorySites.facing(service.post_position(i), c)
		var post := StorySites.prop(service.world, _ring, site, "ScalePost", Vector3.ZERO)
		if service.world.wants_visuals():
			var beam := PropModel.add_part(post, StorySites.MODEL, "ScaleBeam", Vector3(0, PIVOT, 0), null, StorySites.SCORCH)
			if beam != null:
				beam.set_meta("post", i)
				_beams.append(beam)
	if service.world.wants_visuals():
		DetailCulling.follow_preset(service.world, [_ring] as Array[Node])


func _process(_delta: float) -> void:
	if _beams.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(service.world.environment.get_poi("ruin_ring")) > NEAR * NEAR:
		return
	var env := service.world.environment
	var alive := service.ring != WorldChanges.Stage.ASLEEP
	var clock := env.get_world_clock()
	var rest := service.config.beam_rest
	for beam: MeshInstance3D in _beams:
		var tilt := DEAD_TILT
		if alive:
			var i := int(beam.get_meta("post"))
			tilt = service.config.beam_swing * (rest * sin(clock * 0.6 + i * 1.9) + (1.0 - rest) * env.pulse_strength_at(beam.global_position))
		beam.rotation.z = deg_to_rad(tilt)


## Slow pale motes over the platform: air that something below keeps moving.
func _make_motes() -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(service.config.air_radius * 0.75, 0.3, service.config.air_radius * 0.75)
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.18
	pm.initial_velocity_max = 0.4
	pm.gravity = Vector3.ZERO
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(0.9, 0.95, 0.9, 0.0), Color(0.9, 0.95, 0.88, 0.6), Color(0.9, 0.95, 0.9, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	var tex := GradientTexture1D.new()
	tex.gradient = ramp
	pm.color_ramp = tex
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.045
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = "Air"
	p.amount = MOTES
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.process_material = pm
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = 60.0
	p.visibility_aabb = AABB(Vector3(-10, -1, -10), Vector3(20, 6, 20))
	p.amount_ratio = service.world.environment.get_particle_density()
	return p
