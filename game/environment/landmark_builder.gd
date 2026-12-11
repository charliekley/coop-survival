class_name LandmarkBuilder
extends RefCounted
## Builds the exploration landmarks GameEnvironment placed (see LandmarkSpec): ancient black-stone
## structures with teal light seams, a titanic fossil, crystal geysers, a glowing pool and a second
## escape pod. Collision (layer 1) is always built so the host and headless runs agree; meshes, lights,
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
## Lost pod: lathe profile radii / heights (same shape as the survivors' pod, see PoiBuilder).
const POD_RADII: Array[float] = [0.0, 1.0, 1.3, 1.38, 1.38, 1.25, 0.9, 0.0]
const POD_YS: Array[float] = [0.0, 0.08, 0.7, 1.4, 2.0, 2.7, 3.3, 3.6]
const POD_TILT_DEG: float = 36.0
const POD_SINK: float = 0.5
const POD_GAP_DEG: float = 95.0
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
## Scorched furrow behind the pod: from START to LENGTH meters back, width near -> far end (m),
## sideways wander, quad overlap factor, height above the ground and per-quad layering (no z-fight).
const POD_TRAIL_START: float = 1.0
const POD_TRAIL_LENGTH: float = 30.0
const POD_TRAIL_SEGMENTS: int = 8
const POD_TRAIL_WIDTH: Vector2 = Vector2(6.0, 2.4)
const POD_TRAIL_WANDER: float = 0.5
const POD_TRAIL_OVERLAP: float = 1.6
const POD_TRAIL_LIFT: float = 0.05
const POD_TRAIL_LAYER: float = 0.003
const POD_FRAGMENTS: int = 7
const POD_FRAGMENT_SIZE: Vector2 = Vector2(0.4, 1.3)
const POD_FRAGMENT_THICKNESS: float = 0.06
const POD_FRAGMENT_TILT: float = 0.3
const POD_FRAGMENT_SEED: int = 700
## A thin smoke thread from the torn hatch, visible from far away.
const POD_SMOKE_SCALE: float = 1.1
const POD_SMOKE_LIFT: float = 0.3
const POD_SMOKE_COLOR: Color = Color(0.24, 0.22, 0.26, 0.6)
## The furrow is darker than the crash site's scorch patches (scorch.gdshader strength).
const POD_TRAIL_STRENGTH: float = 1.0
## Ploughed-up dirt along both edges of the furrow's first stretch: count, reach (m), lump radius (m),
## squash (height / width) and soil colours (underside -> top).
const POD_BERMS: int = 14
const POD_BERM_REACH: float = 16.0
const POD_BERM_RADIUS: Vector2 = Vector2(0.45, 0.95)
const POD_BERM_SQUASH: float = 0.45
const POD_BERM_BOTTOM: Color = Color(0.12, 0.1, 0.1)
const POD_BERM_TOP: Color = Color(0.3, 0.24, 0.22)
const POD_BERM_SEED: int = 760
const POD_BERM_LUMPINESS: float = 0.3
## Lumps sit between these fractions of the furrow's half width from its centre line.
const POD_BERM_JITTER: Vector2 = Vector2(0.8, 1.15)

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
	# The way it came in: a long scorched furrow behind it, hull fragments along it, smoke, a beacon mast.
	var back := Basis(Vector3.UP, yaw) * Vector3.LEFT
	holder.add_child(_pod_trail(holder.position, back, rng))
	_pod_fragments(holder, back, rng)
	_pod_berms(holder, back, rng)
	var top := xf * Vector3(0.0, POD_YS[POD_YS.size() - 1], 0.0)
	holder.add_child(_plume(top + Vector3.UP * POD_SMOKE_LIFT, POD_SMOKE_SCALE, "Smoke", POD_SMOKE_COLOR))
	# Antenna mast with the blinking beacon: a thin vertical line that reads from far away.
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


## One mesh of scorch quads (UV 0..1 each, for scorch.gdshader) laid on the terrain from the pod back
## along `back`: wide where the pod came to rest, narrowing toward where it first touched down.
func _pod_trail(origin: Vector3, back: Vector3, rng: RandomNumberGenerator) -> MeshInstance3D:
	var side := back.cross(Vector3.UP).normalized()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var step := POD_TRAIL_LENGTH / float(POD_TRAIL_SEGMENTS)
	# Each quad is longer than its step so the soft-edged patches overlap into one furrow.
	var half_l := step * POD_TRAIL_OVERLAP * 0.5
	for i in POD_TRAIL_SEGMENTS:
		var f := float(i) / float(POD_TRAIL_SEGMENTS - 1)
		var center := back * (POD_TRAIL_START + step * float(i)) + side * rng.randf_range(-1.0, 1.0) * POD_TRAIL_WANDER
		var half_w := lerpf(POD_TRAIL_WIDTH.x, POD_TRAIL_WIDTH.y, f) * 0.5
		var base := verts.size()
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var p := center + back * c.x * half_l + side * c.y * half_w
			var w := origin + p
			verts.append(Vector3(p.x, _env.get_height(w.x, w.z) - origin.y + POD_TRAIL_LIFT + float(i) * POD_TRAIL_LAYER, p.z))
			uvs.append(Vector2(c.x * 0.5 + 0.5, c.y * 0.5 + 0.5))
			normals.append(Vector3.UP)
		indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Trail"
	mi.mesh = mesh
	var mat := _mats.scorch.duplicate() as ShaderMaterial
	mat.set_shader_parameter("strength", POD_TRAIL_STRENGTH)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Dark soil lumps thrown up along both edges of the furrow (one mesh, visual only).
func _pod_berms(holder: Node3D, back: Vector3, rng: RandomNumberGenerator) -> void:
	var side := back.cross(Vector3.UP).normalized()
	var pm := ProcMesh.new()
	for i in POD_BERMS:
		var d := rng.randf_range(POD_TRAIL_START, POD_BERM_REACH)
		var f := d / POD_TRAIL_LENGTH
		var edge := lerpf(POD_TRAIL_WIDTH.x, POD_TRAIL_WIDTH.y, f) * 0.5 * (1.0 if i % 2 == 0 else -1.0)
		var p := back * d + side * edge * rng.randf_range(POD_BERM_JITTER.x, POD_BERM_JITTER.y)
		var w := holder.position + p
		p.y = _env.get_height(w.x, w.z) - holder.position.y
		var r := rng.randf_range(POD_BERM_RADIUS.x, POD_BERM_RADIUS.y)
		var lump := ProcMeshes.rock(_env.world_seed + POD_BERM_SEED + i, r, POD_BERM_LUMPINESS, POD_BERM_BOTTOM, POD_BERM_TOP)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, POD_BERM_SQUASH, 1.0))
		pm.append(lump, Transform3D(basis, p))
	var mi := MeshInstance3D.new()
	mi.name = "Berms"
	mi.mesh = pm.to_mesh()
	mi.material_override = _mats.rock
	holder.add_child(mi)


## Torn hull plates strewn along the furrow (visual only; too small to block anyone).
func _pod_fragments(holder: Node3D, back: Vector3, rng: RandomNumberGenerator) -> void:
	var side := back.cross(Vector3.UP).normalized()
	var pm := ProcMesh.new()
	for i in POD_FRAGMENTS:
		var d := rng.randf_range(POD_TRAIL_START, POD_TRAIL_LENGTH)
		var p := back * d + side * rng.randf_range(-1.0, 1.0) * POD_TRAIL_WIDTH.x
		var w := holder.position + p
		p.y = _env.get_height(w.x, w.z) - holder.position.y
		var size := Vector2(rng.randf_range(POD_FRAGMENT_SIZE.x, POD_FRAGMENT_SIZE.y), rng.randf_range(POD_FRAGMENT_SIZE.x, POD_FRAGMENT_SIZE.y))
		var plate := ProcMeshes.panel(size, POD_FRAGMENT_THICKNESS, _env.world_seed + POD_FRAGMENT_SEED + i)
		var tilt := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-POD_FRAGMENT_TILT, POD_FRAGMENT_TILT))
		pm.append(plate, Transform3D(tilt, p))
	var mi := MeshInstance3D.new()
	mi.name = "Fragments"
	mi.mesh = pm.to_mesh()
	mi.material_override = _mats.hull
	holder.add_child(mi)
