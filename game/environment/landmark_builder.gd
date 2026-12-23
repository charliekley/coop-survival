class_name LandmarkBuilder
extends RefCounted
## Builds the exploration landmarks GameEnvironment placed (see LandmarkSpec): ancient black-stone
## structures with teal light seams, a titanic fossil, crystal geysers, a glowing pool and a second,
## long-abandoned escape pod. Collision (layer 1) is always built so the host and headless runs agree; meshes, lights,
## water and particles only on clients. Everything is a pure function of the seed and the spec.

## Each landmark's holder node is named HOLDER_PREFIX + id (other systems attach to its bodies, e.g.
## ScanProps makes them scannable).
const HOLDER_PREFIX: String = "Landmark_"
const WATER_SHADER: String = "res://game/environment/shaders/glow_pool.gdshader"
const WATER_SEGMENTS: int = 32
const PLUME_LIFETIME: float = 4.0
const PLUME_AMOUNT: int = 24
const PLUME_HEIGHT: float = 9.0
const PLUME_SIZE: Vector2 = Vector2(1.2, 3.5)
const PLUME_COLOR: Color = Color(0.75, 0.9, 1.0, 0.35)
## Lost pod (model: spec.model_path, tools/blender/pod.py lost_pod.glb; origin on the ground under the
## cabin floor centre, hatch at +Z, sunk spec.model_sink into the ground): pitched back so the open hatch
## faces up out of the dirt and the far side is buried, plus a small roll.
const POD_PITCH_DEG: float = 24.0
const POD_ROLL_DEG: float = 7.0
## Height of the roof crown above the model origin (pod.py CROWN_Z): the beacon mast stands on it.
const POD_CROWN_HEIGHT: float = 4.05
const POD_BEACON_COLOR: Color = Color(1.0, 0.3, 0.15)
const POD_BEACON_ENERGY: float = 2.5
const POD_BEACON_RANGE: float = 9.0
const POD_BEACON_RADIUS: float = 0.24
## Bulb emission at the flash, relative to the shared warning glow.
const POD_BEACON_FLASH: float = 2.5
## Blink: fade out, flash back, pause (seconds).
const POD_BLINK: Vector3 = Vector3(0.6, 0.15, 0.5)
const POD_MAST_HEIGHT: float = 2.6
const POD_MAST_RADIUS: float = 0.035
const POD_MAST_SEGMENTS: int = 6
## Weathered hull plates and grown-over soil mounds strewn behind it, from START to REACH meters back,
## within SPREAD meters either side.
const POD_TRAIL_START: float = 3.5
const POD_TRAIL_REACH: float = 22.0
const POD_TRAIL_SPREAD: float = 3.0
const POD_FRAGMENTS: int = 6
const POD_FRAGMENT_SIZE: Vector2 = Vector2(0.4, 1.3)
const POD_FRAGMENT_THICKNESS: float = 0.06
const POD_FRAGMENT_TILT: float = 0.3
const POD_FRAGMENT_SINK: float = 0.08
const POD_FRAGMENT_SEED: int = 700
## Soil mounds: count, lump radius (m), squash (height / width) and soil colours (underside -> top).
const POD_BERMS: int = 10
const POD_BERM_RADIUS: Vector2 = Vector2(0.6, 1.3)
const POD_BERM_SQUASH: float = 0.4
const POD_BERM_BOTTOM: Color = Color(0.1, 0.16, 0.14)
const POD_BERM_TOP: Color = Color(0.16, 0.3, 0.24)
const POD_BERM_SEED: int = 760
const POD_BERM_LUMPINESS: float = 0.3

var _env: GameEnvironment
var _parent: Node3D
var _mats: EnvMaterials
var _visual: bool = false
## The landmarks' glow lights (GameEnvironment swells them with the heartbeat).
var lights: Array[OmniLight3D] = []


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
		holder.name = HOLDER_PREFIX + spec.id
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
			lights.append(l)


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


## Rising vapour (or smoke) column over a vent (cheap billboards; trimmed by the particle preset).
func _plume(pos: Vector3, s: float, node_name: String, color: Color = PLUME_COLOR) -> GPUParticles3D:
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(color, 0.0), color, Color(color, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	var puff := Gradient.new()
	puff.offsets = PackedFloat32Array([0.0, 0.35, 0.7, 1.0])  # soft edge: a straight fade reads as a ball
	puff.colors = PackedColorArray([Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.42), Color(1, 1, 1, 0.09), Color(1, 1, 1, 0)])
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
	_mats.dim_at_night(qm)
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
	var disc := water_disc(spec.water_radius, WATER_SEGMENTS)
	var mat := ShaderMaterial.new()
	mat.shader = load(WATER_SHADER) as Shader
	mat.set_shader_parameter("deep_color", spec.water_color)
	mat.set_shader_parameter("glow_color", spec.water_glow)
	mat.set_shader_parameter("radius", spec.water_radius)
	_mats.follow_night_glow(mat, "night_glow")
	_mats.follow_heartbeat(mat, _env.heartbeat_config.pool_gain)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = disc.to_mesh()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floor_y := _env.get_height(holder.position.x, holder.position.z)
	mi.position = Vector3(0.0, floor_y - holder.position.y + spec.water_level, 0.0)
	holder.add_child(mi)


## Flat water disc facing up (+Y normals, clockwise from above), centred on the origin.
static func water_disc(radius: float, segments: int) -> ProcMesh:
	var disc := ProcMesh.new()
	var c := Color.WHITE
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		disc.add_triangle(Vector3.ZERO, Vector3(cos(a0), 0.0, sin(a0)) * radius, Vector3(cos(a1), 0.0, sin(a1)) * radius, c, c, c)
	return disc


## A second escape pod from the Meridian, down long before the survivors': half buried and grown over,
## hatch gaping open, the cabin empty; only its beacon still blinks.
func _lost_pod(holder: Node3D, spec: LandmarkSpec, rng: RandomNumberGenerator) -> void:
	var yaw := rng.randf() * TAU
	var tilt := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, deg_to_rad(POD_ROLL_DEG)) * Basis(Vector3.RIGHT, -deg_to_rad(POD_PITCH_DEG))
	var ground := _env.get_height(holder.position.x, holder.position.z) - holder.position.y
	var xf := Transform3D(tilt.scaled(Vector3.ONE * spec.model_scale), Vector3(0.0, ground - spec.model_sink, 0.0))
	var shape := PropModel.collision_shape(spec.model_path)
	if shape == null:
		push_warning("LandmarkBuilder: no lost pod model at %s" % spec.model_path)
		return
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = xf
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	holder.add_child(body)
	if not _visual:
		return
	var meshes := PropModel.load_meshes(spec.model_path)
	for mesh_name: String in meshes:
		if mesh_name == PropModel.COLLISION_MESH:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Pod" + mesh_name
		mi.mesh = meshes[mesh_name]
		mi.transform = xf
		if mesh_name == PropModel.GLASS_MESH:
			mi.material_override = PropModel.glass_material()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.material_override = PropModel.material()
			mi.set_instance_shader_parameter(PropModel.GROUND_OFFSET_PARAM, -spec.model_sink)
		holder.add_child(mi)
	# Behind it, where it skidded in long ago: grown-over soil mounds and a few weathered hull plates.
	var back := Basis(Vector3.UP, yaw) * Vector3.LEFT
	_pod_fragments(holder, back, rng)
	_pod_berms(holder, back, rng)
	var top := xf * (Vector3.UP * POD_CROWN_HEIGHT)
	# Antenna mast with the blinking beacon (still on its own battery): reads from far away.
	var mast := MeshInstance3D.new()
	mast.name = "Mast"
	var rod := CylinderMesh.new()
	rod.top_radius = POD_MAST_RADIUS
	rod.bottom_radius = POD_MAST_RADIUS
	rod.height = POD_MAST_HEIGHT
	rod.radial_segments = POD_MAST_SEGMENTS
	rod.rings = 1
	mast.mesh = rod
	mast.material_override = _mats.dark_metal
	mast.position = top + Vector3.UP * POD_MAST_HEIGHT * 0.5
	holder.add_child(mast)
	var glow := _mats.warning_glow.duplicate() as StandardMaterial3D
	var beacon := MeshInstance3D.new()
	beacon.name = "Beacon"
	var bulb := SphereMesh.new()
	bulb.radius = POD_BEACON_RADIUS
	bulb.height = POD_BEACON_RADIUS * 2.0
	bulb.radial_segments = POD_MAST_SEGMENTS * 2
	bulb.rings = POD_MAST_SEGMENTS
	beacon.mesh = bulb
	beacon.material_override = glow
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.position = top + Vector3.UP * POD_MAST_HEIGHT
	holder.add_child(beacon)
	var l := OmniLight3D.new()
	l.name = "BeaconLight"
	l.light_color = POD_BEACON_COLOR
	l.light_energy = POD_BEACON_ENERGY
	l.omni_range = POD_BEACON_RANGE
	l.shadow_enabled = false
	l.position = beacon.position + Vector3.UP * POD_BEACON_RADIUS * 2.0
	holder.add_child(l)
	# Blink: light and bulb together (the bulb's glow is what you see from a distance).
	var on := glow.emission_energy_multiplier * POD_BEACON_FLASH
	glow.emission_energy_multiplier = on
	var blink := l.create_tween().set_loops()
	blink.tween_property(l, "light_energy", 0.0, POD_BLINK.x)
	blink.parallel().tween_property(glow, "emission_energy_multiplier", 0.0, POD_BLINK.x)
	blink.tween_property(l, "light_energy", POD_BEACON_ENERGY, POD_BLINK.y)
	blink.parallel().tween_property(glow, "emission_energy_multiplier", on, POD_BLINK.y)
	blink.tween_interval(POD_BLINK.z)


## A point `back` of the pod, between the trail's start and reach, scattered sideways, on the ground.
func _trail_spot(holder: Node3D, back: Vector3, rng: RandomNumberGenerator, sink: float) -> Vector3:
	var side := back.cross(Vector3.UP).normalized()
	var p := back * rng.randf_range(POD_TRAIL_START, POD_TRAIL_REACH) + side * rng.randf_range(-1.0, 1.0) * POD_TRAIL_SPREAD
	var w := holder.position + p
	p.y = _env.get_height(w.x, w.z) - holder.position.y - sink
	return p


## Grown-over soil mounds the pod ploughed up behind it (one mesh, visual only).
func _pod_berms(holder: Node3D, back: Vector3, rng: RandomNumberGenerator) -> void:
	var pm := ProcMesh.new()
	for i in POD_BERMS:
		var p := _trail_spot(holder, back, rng, 0.0)
		var r := rng.randf_range(POD_BERM_RADIUS.x, POD_BERM_RADIUS.y)
		var lump := ProcMeshes.rock(_env.world_seed + POD_BERM_SEED + i, r, POD_BERM_LUMPINESS, POD_BERM_BOTTOM, POD_BERM_TOP)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, POD_BERM_SQUASH, 1.0))
		pm.append(lump, Transform3D(basis, p))
	var mi := MeshInstance3D.new()
	mi.name = "Berms"
	mi.mesh = pm.to_mesh()
	mi.material_override = _mats.rock
	holder.add_child(mi)


## Weathered hull plates half sunk along the old skid (visual only; too small to block anyone).
func _pod_fragments(holder: Node3D, back: Vector3, rng: RandomNumberGenerator) -> void:
	var pm := ProcMesh.new()
	for i in POD_FRAGMENTS:
		var p := _trail_spot(holder, back, rng, POD_FRAGMENT_SINK)
		var size := Vector2(rng.randf_range(POD_FRAGMENT_SIZE.x, POD_FRAGMENT_SIZE.y), rng.randf_range(POD_FRAGMENT_SIZE.x, POD_FRAGMENT_SIZE.y))
		var plate := ProcMeshes.panel(size, POD_FRAGMENT_THICKNESS, _env.world_seed + POD_FRAGMENT_SEED + i)
		var tilt := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-POD_FRAGMENT_TILT, POD_FRAGMENT_TILT))
		pm.append(plate, Transform3D(tilt, p))
	var mi := MeshInstance3D.new()
	mi.name = "Fragments"
	mi.mesh = pm.to_mesh()
	mi.material_override = _mats.hull
	holder.add_child(mi)
