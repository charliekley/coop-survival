class_name LandmarkBuilder
extends RefCounted
## Builds the exploration landmarks GameEnvironment placed (see LandmarkSpec): ancient black-stone
## structures with teal light seams, a titanic fossil, crystal geysers, a glowing pool and a second
## escape pod. Collision (layer 1) is always built so the host and headless runs agree; meshes, lights,
## water and particles only on clients. Everything is a pure function of the seed and the spec.

const WATER_SHADER: String = "res://game/environment/shaders/glow_pool.gdshader"
const WATER_SEGMENTS: int = 32
const PLUME_LIFETIME: float = 4.0
const PLUME_AMOUNT: int = 24
const PLUME_HEIGHT: float = 9.0
const PLUME_SIZE: Vector2 = Vector2(1.2, 3.5)
const PLUME_COLOR: Color = Color(0.75, 0.9, 1.0, 0.35)
## Lost pod: lathe profile radii / heights (same shape as the survivors' pod, see PoiBuilder).
const POD_RADII: Array[float] = [0.0, 1.0, 1.3, 1.38, 1.38, 1.25, 0.9, 0.0]
const POD_YS: Array[float] = [0.0, 0.08, 0.7, 1.4, 2.0, 2.7, 3.3, 3.6]
const POD_TILT_DEG: float = 28.0
const POD_SINK: float = 0.5
const POD_GAP_DEG: float = 95.0
const POD_BEACON_COLOR: Color = Color(1.0, 0.3, 0.15)
const POD_BEACON_ENERGY: float = 1.5
const POD_BEACON_RANGE: float = 6.0
## Blink: fade out, flash back, pause (seconds).
const POD_BLINK: Vector3 = Vector3(0.6, 0.15, 0.5)
const POD_FURROW_SIZE: Vector2 = Vector2(3.5, 8.0)  # stays inside the flat pad (flat_radius 12)

var _env: GameEnvironment
var _parent: Node3D
var _mats: EnvMaterials
var _visual: bool = false


func build(env: GameEnvironment, parent: Node3D, mats: EnvMaterials) -> void:
	_env = env
	_mats = mats
	_visual = mats != null
	_parent = Node3D.new()
	_parent.name = "Landmarks"
	parent.add_child(_parent)
	for spec: LandmarkSpec in env.config.landmarks:
		if not env.get_landmarks().has(spec.id):
			continue
		var at := env.get_poi(spec.id)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([env.world_seed, spec.id])
		var holder := Node3D.new()
		holder.name = "Landmark_" + spec.id
		holder.position = at
		_parent.add_child(holder)
		match spec.kind:
			LandmarkSpec.Kind.STRUCTURE:
				var crash := env.get_poi("crash_site")
				# The broad face (model +Z) looks back toward the crash site so it is seen from afar.
				_model(holder, spec, Vector3.ZERO, atan2(crash.x - at.x, crash.z - at.z))
			LandmarkSpec.Kind.GEYSER_FIELD:
				_geysers(holder, spec, rng)
			LandmarkSpec.Kind.POOL:
				_pool(holder, spec, rng)
			LandmarkSpec.Kind.LOST_POD:
				_lost_pod(holder, spec, rng)
		if _visual and spec.light_energy > 0.0:
			var l := OmniLight3D.new()
			l.name = "Glow"
			l.light_color = spec.light_color
			l.light_energy = spec.light_energy
			l.omni_range = spec.light_range
			l.shadow_enabled = false
			l.position = Vector3.UP * spec.light_height
			holder.add_child(l)


## Places the spec's model at `offset` (local to holder, y snapped to the terrain) with collision.
func _model(holder: Node3D, spec: LandmarkSpec, offset: Vector3, yaw: float, scale: float = 1.0) -> void:
	var meshes := FloraScatter.load_model_meshes(spec.model_path)
	if meshes.is_empty():
		push_warning("LandmarkBuilder: no model at %s" % spec.model_path)
		return
	var mesh := meshes[0]
	var s := spec.model_scale * scale
	var world := holder.position + offset
	var ground := _env.get_height(world.x, world.z)
	var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s),
		Vector3(offset.x, ground - holder.position.y - spec.model_sink * s, offset.z))
	if spec.solid:
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1
		body.collision_mask = 0
		body.transform = xf
		var cs := CollisionShape3D.new()
		cs.shape = mesh.create_trimesh_shape()
		body.add_child(cs)
		holder.add_child(body)
	if _visual:
		var mi := MeshInstance3D.new()
		mi.name = "Model"
		mi.mesh = mesh
		mi.material_override = _mats.landmark_material(spec.glow_floor)
		mi.transform = xf
		holder.add_child(mi)


func _geysers(holder: Node3D, spec: LandmarkSpec, rng: RandomNumberGenerator) -> void:
	for i in spec.instances:
		var off := Vector3.ZERO
		if i > 0:
			var a := rng.randf() * TAU
			off = Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(spec.spread * 0.45, spec.spread)
		var s := rng.randf_range(0.7, 1.15) if i > 0 else 1.25
		_model(holder, spec, off, rng.randf() * TAU, s)
		if _visual:
			var world := holder.position + off
			var top := Vector3(off.x, _env.get_height(world.x, world.z) - holder.position.y + 1.5 * s, off.z)
			holder.add_child(_plume(top, s, "Plume_%d" % i))


## Rising, glittering vapour column over a vent (cheap billboards; trimmed by the particle preset).
func _plume(pos: Vector3, s: float, node_name: String) -> GPUParticles3D:
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(PLUME_COLOR, 0.0), PLUME_COLOR, Color(PLUME_COLOR, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	var puff := Gradient.new()
	puff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = puff
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = PLUME_HEIGHT / PLUME_LIFETIME * 0.8 * s
	pm.initial_velocity_max = PLUME_HEIGHT / PLUME_LIFETIME * 1.3 * s
	pm.gravity = Vector3(0.3, -0.2, 0.1)
	pm.scale_min = PLUME_SIZE.x * s
	pm.scale_max = PLUME_SIZE.y * s
	pm.color_ramp = ramp_tex
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5 * s
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = PLUME_AMOUNT
	p.lifetime = PLUME_LIFETIME
	p.process_material = pm
	p.draw_pass_1 = quad
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, PLUME_HEIGHT * 2.0, 12))
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	return p


func _pool(holder: Node3D, spec: LandmarkSpec, _rng: RandomNumberGenerator) -> void:
	_model(holder, spec, Vector3.ZERO, 0.0)
	if not _visual:
		return
	var disc := ProcMesh.new()
	var c := Color.WHITE
	for i in WATER_SEGMENTS:
		var a0 := TAU * float(i) / float(WATER_SEGMENTS)
		var a1 := TAU * float(i + 1) / float(WATER_SEGMENTS)
		disc.add_triangle(Vector3.ZERO, Vector3(cos(a1), 0.0, sin(a1)) * spec.water_radius,
			Vector3(cos(a0), 0.0, sin(a0)) * spec.water_radius, c, c, c)
	var mat := ShaderMaterial.new()
	mat.shader = load(WATER_SHADER) as Shader
	mat.set_shader_parameter("deep_color", spec.water_color)
	mat.set_shader_parameter("glow_color", spec.water_glow)
	mat.set_shader_parameter("radius", spec.water_radius)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = disc.to_mesh()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floor_y := _env.get_height(holder.position.x, holder.position.z)
	mi.position = Vector3(0.0, floor_y - holder.position.y + spec.water_level, 0.0)
	holder.add_child(mi)


## A second escape pod from the Meridian: nose-down in the dirt, hatch torn open, beacon still blinking.
func _lost_pod(holder: Node3D, spec: LandmarkSpec, rng: RandomNumberGenerator) -> void:
	var prof := PackedVector2Array()
	var cols := PackedColorArray()
	var band: Array[Color] = [Color(0.2, 0.2, 0.24), Color(0.2, 0.2, 0.24), Color(0.6, 0.66, 0.7),
		Color(0.8, 0.42, 0.18), Color(0.6, 0.66, 0.7), Color(0.55, 0.6, 0.65), Color(0.3, 0.28, 0.3), Color(0.15, 0.13, 0.14)]
	for i in POD_RADII.size():
		prof.append(Vector2(POD_RADII[i], POD_YS[i]))
		cols.append(band[i])
	var gap := deg_to_rad(POD_GAP_DEG)
	var open := rng.randf() * TAU
	var shell := ProcMeshes.lathe(prof, cols, 16, Vector2(open + gap * 0.5, open + TAU - gap * 0.5), true, null, 0.0, 1.0, _env.world_seed + 9)
	var yaw := rng.randf() * TAU
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, deg_to_rad(POD_TILT_DEG))
	var ground := _env.get_height(holder.position.x, holder.position.z) - holder.position.y
	var xf := Transform3D(basis, Vector3(0.0, ground - POD_SINK, 0.0))
	var world_pm := ProcMesh.new()
	world_pm.append(shell, xf)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(world_pm.faces())
	shape.backface_collision = true
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	holder.add_child(body)
	if not _visual:
		return
	var mi := MeshInstance3D.new()
	mi.name = "PodShell"
	mi.mesh = world_pm.to_mesh()
	mi.material_override = _mats.hull
	holder.add_child(mi)
	# Gouge: a dark furrow of scorched earth the pod ploughed on landing.
	var scorch := MeshInstance3D.new()
	scorch.name = "Furrow"
	var quad := PlaneMesh.new()
	quad.size = POD_FURROW_SIZE
	scorch.mesh = quad
	scorch.material_override = _mats.scorch
	scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scorch.rotation.y = yaw + PI * 0.5
	scorch.position = Vector3(0.0, ground + 0.04, 0.0) + Basis(Vector3.UP, yaw) * Vector3(-POD_FURROW_SIZE.y * 0.4, 0.0, 0.0)
	holder.add_child(scorch)
	var beacon := MeshInstance3D.new()
	beacon.name = "Beacon"
	var bulb := SphereMesh.new()
	bulb.radius = 0.12
	bulb.height = 0.24
	beacon.mesh = bulb
	beacon.material_override = _mats.warning_glow
	beacon.position = xf * Vector3(0.0, POD_YS[POD_YS.size() - 1], 0.0)
	holder.add_child(beacon)
	var l := OmniLight3D.new()
	l.name = "BeaconLight"
	l.light_color = POD_BEACON_COLOR
	l.light_energy = POD_BEACON_ENERGY
	l.omni_range = POD_BEACON_RANGE
	l.position = beacon.position + Vector3.UP * 0.4
	holder.add_child(l)
	var blink := l.create_tween().set_loops()
	blink.tween_property(l, "light_energy", 0.0, POD_BLINK.x)
	blink.tween_property(l, "light_energy", POD_BEACON_ENERGY, POD_BLINK.y)
	blink.tween_interval(POD_BLINK.z)
