class_name PoiBuilder
extends RefCounted
## Builds the hand-placed landmarks: Meridian wreck, escape pod, cave grotto, artifact ring,
## aft section wreck, boulders.
## Collision (layer 1) is always built (deterministic, from CPU-side ProcMesh data); meshes, lights
## and particles only on clients.

const HULL_LENGTH: float = 14.0
const HULL_RADIUS: float = 4.3
const HULL_OFFSET: Vector3 = Vector3(-13.0, 1.7, -9.0)
const HULL_YAW_DEG: float = 28.0
const HULL_ROLL_DEG: float = 10.0
const HULL_PITCH_DEG: float = 6.0
const NACELLE_OFFSET: Vector3 = Vector3(-3.0, 0.9, -18.0)
const POD_GAP_DEG: float = 70.0
const POD_HEIGHT: float = 3.6
const SMOKE_AMOUNT: int = 20
const SMOKE_LIFETIME: float = 6.0
const ROCK_VARIANTS: int = 4
const BOULDER_MODEL := "res://assets/models/flora/boulder.glb"
## How far boulders sink into the ground, as a fraction of their scale (procedural / Blender model).
const BOULDER_SINK: float = 0.2
const BOULDER_MODEL_SINK: float = 0.15
## Steepest ground (surface normal Y) a lone boulder may sit on.
const BOULDER_MIN_NORMAL_Y: float = 0.8
## Aft section (second wreck): hull lies along local +X behind the scannables (which sit at z >= 0).
const AFT_HULL_LENGTH: float = 16.0
const AFT_HULL_RADIUS: float = 4.6
const AFT_HULL_OFFSET: Vector3 = Vector3(-8.0, 2.6, -10.0)
const AFT_GAP_DEG: float = 127.0
const AFT_GAP_WIDTH_DEG: float = 110.0
const AFT_PITCH_DEG: float = 6.0
## Distress beam over the aft section: visible through fog from the crash site.
const DISTRESS_COLOR: Color = Color(1.0, 0.35, 0.2)
const DISTRESS_BEAM_RADIUS: float = 0.4
const DISTRESS_BEAM_HEIGHT: float = 90.0
const DISTRESS_BEAM_ALPHA: float = 0.3
const AFT_ENGINE_SPACING: float = 2.4

var _env: GameEnvironment
var _cfg: EnvironmentConfig
var _mats: EnvMaterials
var _parent: Node3D
var _visual: bool = false
var _rock_shapes: Array[ConvexPolygonShape3D] = []
var _rock_meshes: Array[ArrayMesh] = []


func build(env: GameEnvironment, parent: Node3D, mats: EnvMaterials) -> void:
	_env = env
	_cfg = env.config
	_mats = mats
	_parent = parent
	_visual = DisplayServer.get_name() != "headless" and mats != null
	_build_wreck()
	_build_pod()
	_build_cave()
	_build_artifact_site()
	_build_aft_section()
	_build_boulders()


# --- helpers -----------------------------------------------------------------------------------------

func _body(node_name: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = node_name
	b.collision_layer = 1
	b.collision_mask = 0
	_parent.add_child(b)
	return b


func _add_trimesh(body: StaticBody3D, pm: ProcMesh) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(pm.faces())
	shape.backface_collision = true
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)


func _add_convex(body: StaticBody3D, pm: ProcMesh) -> void:
	var shape := ConvexPolygonShape3D.new()
	shape.points = pm.points()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)


func _add_visual(pm: ProcMesh, material: Material, node_name: String, shadows: bool = true) -> MeshInstance3D:
	if not _visual:
		return null
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = pm.to_mesh()
	mi.material_override = material
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(mi)
	return mi


## Copy of `pm` with `xf` baked in (so collision and visuals share world-space coordinates).
func _baked(pm: ProcMesh, xf: Transform3D) -> ProcMesh:
	var out := ProcMesh.new()
	out.append(pm, xf)
	return out


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, _env.get_height(p.x, p.z), p.z)


func _light(pos: Vector3, color: Color, energy: float, light_range: float, node_name: String) -> void:
	if not _visual:
		return
	var l := OmniLight3D.new()
	l.name = node_name
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.shadow_enabled = false
	l.position = pos
	_parent.add_child(l)


# --- crash site --------------------------------------------------------------------------------------

func _build_wreck() -> void:
	var crash := _env.get_poi("crash_site")
	var body := _body("WreckBody")
	# Torn hull section lying on its side.
	var profile := PackedVector2Array()
	var cols := PackedColorArray()
	var radii: Array[float] = [0.55, 0.85, 1.0, 1.0, 1.0, 0.96, 0.85]
	for i in radii.size():
		var t := float(i) / float(radii.size() - 1)
		profile.append(Vector2(HULL_RADIUS * radii[i], t * HULL_LENGTH))
		cols.append(Color(0.72, 0.76, 0.84).lerp(Color(0.25, 0.2, 0.22), t * t))
	var shell := ProcMeshes.lathe(profile, cols, 14, Vector2(deg_to_rad(20.0), deg_to_rad(250.0)), false, null, 0.0, 1.0, _env.world_seed)
	var hull_basis := Basis(Vector3.UP, deg_to_rad(HULL_YAW_DEG)) \
		* Basis(Vector3.BACK, deg_to_rad(HULL_ROLL_DEG)) * Basis(Vector3.RIGHT, deg_to_rad(HULL_PITCH_DEG)) \
		* Basis(Vector3.RIGHT, PI * 0.5)
	var hull_xf := Transform3D(hull_basis, crash + HULL_OFFSET)
	var hull_world := _baked(shell, hull_xf)
	_add_trimesh(body, hull_world)
	_add_visual(hull_world, _mats.hull if _visual else null, "WreckHull")
	# Engine nacelle chunk.
	var nac_prof := PackedVector2Array([Vector2(1.0, 0.0), Vector2(1.7, 0.8), Vector2(1.8, 3.0), Vector2(1.5, 5.0), Vector2(1.2, 5.6), Vector2(0.0, 5.8)])
	var nac_cols := PackedColorArray([Color(0.2, 0.18, 0.2), Color(0.45, 0.47, 0.52), Color(0.5, 0.52, 0.58), Color(0.4, 0.42, 0.46), Color(0.15, 0.14, 0.16), Color(0.1, 0.1, 0.1)])
	var nacelle := ProcMeshes.lathe(nac_prof, nac_cols, 10, Vector2(0.0, TAU), true, null, 0.0, 0.0)
	var nac_basis := Basis(Vector3.UP, deg_to_rad(-40.0)) * Basis(Vector3.BACK, deg_to_rad(80.0))
	var nacelle_world := _baked(nacelle, Transform3D(nac_basis, crash + NACELLE_OFFSET))
	_add_trimesh(body, nacelle_world)
	_add_visual(nacelle_world, _mats.hull if _visual else null, "WreckNacelle")
	_light(crash + HULL_OFFSET + Vector3(0, 0.8, 0), Color(1.0, 0.4, 0.15), 2.0, 9.0, "WreckWarningLight")
	if _visual:
		_build_scorch(crash)
		_scatter_panels(crash)
		_smoke(crash + HULL_OFFSET + Vector3(0.0, 3.0, 0.0), "SmokeHull")
		_smoke(crash + NACELLE_OFFSET + Vector3(0.0, 1.5, 0.0), "SmokeNacelle")


func _scatter_panels(crash: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 11
	for i in _cfg.wreck_panel_count:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(7.0, _cfg.crash_flat_radius * 0.9)
		var p := crash + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		if Vector2(p.x, p.z).distance_to(Vector2(_env.get_poi("pod").x, _env.get_poi("pod").z)) < 5.0:
			continue
		p.y = _env.get_height(p.x, p.z) + 0.08
		var pm := ProcMeshes.panel(Vector2(rng.randf_range(1.2, 3.2), rng.randf_range(1.0, 2.6)), 0.14, _env.world_seed + 100 + i)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15)) * Basis(Vector3.BACK, rng.randf_range(-0.15, 0.15))
		_add_visual(_baked(pm, Transform3D(basis, p)), _mats.hull, "Panel_%d" % i)


func _build_scorch(crash: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 21
	var y := _cfg.crash_flat_height + 0.04
	var patches: Array[Array] = [
		[crash + HULL_OFFSET, Vector2(20.0, 18.0), 0.0],
		[crash + Vector3(-22.0, 0, -17.0), Vector2(26.0, 5.0), deg_to_rad(-35.0)],
		[crash + NACELLE_OFFSET, Vector2(10.0, 9.0), 0.4],
	]
	for k in 5:
		var a := rng.randf() * TAU
		var d := rng.randf_range(5.0, 22.0)
		patches.append([crash + Vector3(cos(a) * d, 0, sin(a) * d), Vector2.ONE * rng.randf_range(3.0, 6.0), rng.randf() * TAU])
	for i in patches.size():
		var pos: Vector3 = patches[i][0]
		var size: Vector2 = patches[i][1]
		var yaw: float = patches[i][2]
		var quad := PlaneMesh.new()
		quad.size = size
		var mi := MeshInstance3D.new()
		mi.name = "Scorch_%d" % i
		mi.mesh = quad
		mi.material_override = _mats.scorch
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(pos.x, y + 0.002 * i, pos.z)
		mi.rotation.y = yaw
		_parent.add_child(mi)


func _smoke(pos: Vector3, node_name: String) -> void:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(0.25, 0.23, 0.27, 0.0), Color(0.3, 0.28, 0.32, 0.55), Color(0.35, 0.33, 0.38, 0.0)])
	gradient.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	var puff := Gradient.new()
	puff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = puff
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3.UP
	pmat.spread = 18.0
	pmat.initial_velocity_min = 0.8
	pmat.initial_velocity_max = 1.6
	pmat.gravity = Vector3(0.4, 0.3, 0.2)
	pmat.scale_min = 1.5
	pmat.scale_max = 3.0
	pmat.color_ramp = ramp
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.8
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = tex
	qm.particles_anim_h_frames = 1
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = SMOKE_AMOUNT
	p.lifetime = SMOKE_LIFETIME
	p.process_material = pmat
	p.draw_pass_1 = quad
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -2, -10), Vector3(20, 20, 20))
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	_parent.add_child(p)


# --- escape pod --------------------------------------------------------------------------------------

func _build_pod() -> void:
	var pod := _env.get_poi("pod")
	var crash := _env.get_poi("crash_site")
	var to_crash := Vector2(crash.x - pod.x, crash.z - pod.z)
	var open_angle := atan2(to_crash.y, to_crash.x)
	var gap := deg_to_rad(POD_GAP_DEG)
	var radii: Array[float] = [0.0, 1.0, 1.3, 1.38, 1.38, 1.25, 0.9, 0.0]
	var ys: Array[float] = [0.0, 0.08, 0.7, 1.4, 2.0, 2.7, 3.3, POD_HEIGHT]
	var prof := PackedVector2Array()
	var cols := PackedColorArray()
	var band: Array[Color] = [Color(0.2, 0.2, 0.24), Color(0.2, 0.2, 0.24), Color(0.72, 0.82, 0.88), Color(0.95, 0.5, 0.2), Color(0.72, 0.82, 0.88), Color(0.72, 0.82, 0.88), Color(0.6, 0.72, 0.8), Color(0.45, 0.55, 0.62)]
	for i in radii.size():
		prof.append(Vector2(radii[i], ys[i]))
		cols.append(band[i])
	var shell := ProcMeshes.lathe(prof, cols, 16, Vector2(open_angle + gap * 0.5, open_angle + TAU - gap * 0.5), true)
	var world_shell := _baked(shell, Transform3D(Basis(), pod))
	var body := _body("PodBody")
	_add_trimesh(body, world_shell)
	if not _visual:
		return
	_add_visual(world_shell, _mats.pod_shell, "PodShell")
	var floor_prof := PackedVector2Array([Vector2(0.0, 0.05), Vector2(1.3, 0.05), Vector2(1.4, 0.0)])
	var floor_cols := PackedColorArray([Color(0.3, 0.32, 0.36), Color(0.3, 0.32, 0.36), Color(0.2, 0.2, 0.24)])
	_add_visual(_baked(ProcMeshes.lathe(floor_prof, floor_cols, 14), Transform3D(Basis(), pod)), _mats.dark_metal, "PodFloor", false)
	# Open hatch door swung out beside the opening.
	var door := ProcMeshes.panel(Vector2(1.5, 2.2), 0.1, _env.world_seed + 5)
	var side := Vector3(cos(open_angle + 0.9), 0.0, sin(open_angle + 0.9))
	var door_basis := Basis(Vector3.UP, -(open_angle + 0.9)) * Basis(Vector3.BACK, PI * 0.5)
	_add_visual(_baked(door, Transform3D(door_basis, pod + side * 1.9 + Vector3(0, 1.1, 0))), _mats.hull, "PodHatch")
	# Console with a glowing screen on the far wall.
	var back := Vector3(-cos(open_angle), 0.0, -sin(open_angle))
	var console := MeshInstance3D.new()
	console.name = "PodConsole"
	var box := BoxMesh.new()
	box.size = Vector3(0.9, 0.5, 0.35)
	console.mesh = box
	console.material_override = _mats.screen_glow
	console.position = pod + back * 1.15 + Vector3(0, 1.1, 0)
	console.look_at_from_position(console.position, console.position - back, Vector3.UP)
	_parent.add_child(console)
	_light(pod + Vector3(0, 2.0, 0), Color(1.0, 0.93, 0.8), 1.8, 7.0, "PodLight")


# --- cave ---------------------------------------------------------------------------------------------

func _build_cave() -> void:
	var cave := _env.get_poi("cave")
	var crash := _env.get_poi("crash_site")
	var open_dir := Vector2(crash.x - cave.x, crash.z - cave.z).normalized()
	var open_angle := atan2(open_dir.y, open_dir.x)
	var gap := deg_to_rad(80.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 31
	var body := _body("CaveBody")
	var count := _cfg.cave_rock_count
	for i in count:
		var ang := open_angle + gap * 0.5 + (TAU - gap) * float(i) / float(count - 1)
		var radius := _cfg.cave_ring_radius + rng.randf_range(-0.6, 0.6)
		var r := rng.randf_range(3.6, 4.4)
		var pos := cave + Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
		_cave_rock(body, pos, r, Vector3(1.0, rng.randf_range(1.2, 1.6), 1.0), rng, "CaveWall_%d" % i)
	# Roof slabs.
	for i in 5:
		var ang := open_angle + PI + (float(i) / 5.0) * TAU
		var pos := cave + Vector3(cos(ang) * 3.2, 4.6, sin(ang) * 3.2)
		if i == 0:
			pos = cave + Vector3(0.0, 5.2, 0.0)
		_cave_rock(body, pos, rng.randf_range(3.6, 4.4), Vector3(1.0, 0.55, 1.0), rng, "CaveRoof_%d" % i)
	if not _visual:
		return
	for i in 7:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.8, 3.2)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = rng.randf_range(0.12, 0.25)
		cone.height = rng.randf_range(0.6, 1.4)
		cone.radial_segments = 5
		cone.rings = 1
		var mi := MeshInstance3D.new()
		mi.name = "Crystal_%d" % i
		mi.mesh = cone
		mi.material_override = _mats.crystal
		mi.position = cave + Vector3(cos(a) * d, cone.height * 0.5, sin(a) * d)
		mi.rotation = Vector3(rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.3, 0.3))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_parent.add_child(mi)
	_light(cave + Vector3(0, 1.8, 0), Color(0.62, 0.3, 1.0), 1.3, 14.0, "CaveLight")


func _cave_rock(body: StaticBody3D, pos: Vector3, radius: float, squash: Vector3, rng: RandomNumberGenerator, node_name: String) -> void:
	var pm := ProcMeshes.rock(rng.randi(), radius, 0.3)
	var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(squash)
	var world_pm := _baked(pm, Transform3D(basis, pos))
	_add_convex(body, world_pm)
	_add_visual(world_pm, _mats.rock if _visual else null, node_name)


# --- artifact site -----------------------------------------------------------------------------------

func _build_artifact_site() -> void:
	var art := _env.get_poi("artifact")
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 41
	var body := _body("ArtifactStonesBody")
	for i in _cfg.artifact_stone_count:
		var ang := TAU * float(i) / float(_cfg.artifact_stone_count) + rng.randf_range(-0.08, 0.08)
		var radius := _cfg.artifact_ring_radius + rng.randf_range(-0.4, 0.4)
		var pos := art + Vector3(cos(ang) * radius, 0.0, sin(ang) * radius)
		pos.y = _env.get_height(pos.x, pos.z) - 0.2
		var pm := ProcMeshes.standing_stone(rng.randf_range(2.6, 4.0), rng.randf_range(0.55, 0.85), rng.randi())
		var basis := Basis(Vector3.UP, -ang) * Basis(Vector3.BACK, rng.randf_range(-0.12, 0.12)) * Basis(Vector3.RIGHT, rng.randf_range(-0.1, 0.1))
		var world_pm := _baked(pm, Transform3D(basis, pos))
		_add_convex(body, world_pm)
		_add_visual(world_pm, _mats.stone if _visual else null, "Stone_%d" % i)
	if _visual:
		var dais_prof := PackedVector2Array([Vector2(0.0, 0.06), Vector2(_cfg.artifact_clear_radius + 0.6, 0.06), Vector2(_cfg.artifact_clear_radius + 0.9, 0.0)])
		var c := Color(0.16, 0.15, 0.24)
		var dais := ProcMeshes.lathe(dais_prof, PackedColorArray([c, c, c]), 18)
		_add_visual(_baked(dais, Transform3D(Basis(), Vector3(art.x, art.y, art.z))), _mats.rock, "ArtifactDais", false)
		_light(art + Vector3(0, 2.0, 0), Color(0.35, 1.0, 0.9), 0.8, 10.0, "ArtifactGlow")


# --- aft section -------------------------------------------------------------------------------------

func _build_aft_section() -> void:
	var aft := _env.get_poi("aft_section")
	var body := _body("AftWreckBody")
	var radii: Array[float] = [0.9, 1.0, 1.0, 1.0, 0.97, 0.9]
	var profile := PackedVector2Array()
	var cols := PackedColorArray()
	for i in radii.size():
		var t := float(i) / float(radii.size() - 1)
		profile.append(Vector2(AFT_HULL_RADIUS * radii[i], t * AFT_HULL_LENGTH))
		cols.append(Color(0.3, 0.26, 0.28).lerp(Color(0.7, 0.73, 0.8), sin(t * PI)))
	# 260-degree shell; the torn-open side (centred on AFT_GAP_DEG) faces up and toward the approach.
	var gap := deg_to_rad(AFT_GAP_DEG)
	var half_gap := deg_to_rad(AFT_GAP_WIDTH_DEG) * 0.5
	var shell := ProcMeshes.lathe(profile, cols, 14, Vector2(gap + half_gap, gap + TAU - half_gap), false, null, 0.0, 1.0, _env.world_seed + 7)
	# Lathe axis (+Y) laid along +X with a slight nose-down pitch.
	var hull_basis := Basis(Vector3.BACK, deg_to_rad(AFT_PITCH_DEG)) * Basis(Vector3.BACK, -PI * 0.5)
	var hull_world := _baked(shell, Transform3D(hull_basis, aft + AFT_HULL_OFFSET))
	_add_trimesh(body, hull_world)
	_add_visual(hull_world, _mats.hull if _visual else null, "AftHull")
	var bell_prof := PackedVector2Array([Vector2(0.7, 0.0), Vector2(1.0, 0.6), Vector2(1.4, 1.8), Vector2(1.7, 2.6)])
	var bell_cols := PackedColorArray([Color(0.2, 0.2, 0.22), Color(0.4, 0.38, 0.4), Color(0.25, 0.2, 0.18), Color(0.12, 0.1, 0.1)])
	var bell := ProcMeshes.lathe(bell_prof, bell_cols, 10, Vector2(0.0, TAU), true, null, 0.0, 0.0)
	var bell_basis := Basis(Vector3.BACK, -PI * 0.5) * Basis(Vector3.RIGHT, deg_to_rad(8.0))
	for side: float in [-1.0, 1.0]:
		var at := aft + AFT_HULL_OFFSET + Vector3(AFT_HULL_LENGTH, -0.4, side * AFT_ENGINE_SPACING)
		var bell_world := _baked(bell, Transform3D(bell_basis, at))
		_add_trimesh(body, bell_world)
		_add_visual(bell_world, _mats.hull if _visual else null, "AftEngine%d" % int(side + 1.0))
	_light(aft + AFT_HULL_OFFSET + Vector3(AFT_HULL_LENGTH * 0.5, 1.5, 0.0), Color(0.3, 0.8, 1.0), 1.6, 12.0, "AftEmergencyLight")
	if _visual:
		_smoke(aft + AFT_HULL_OFFSET + Vector3(AFT_HULL_LENGTH + 1.5, 0.5, 0.0), "SmokeAft")
		_distress_beam(aft + AFT_HULL_OFFSET + Vector3(AFT_HULL_LENGTH * 0.5, 0.0, 0.0))


func _distress_beam(base: Vector3) -> void:
	var beam := MeshInstance3D.new()
	beam.name = "AftDistressBeam"
	var m := CylinderMesh.new()
	m.top_radius = DISTRESS_BEAM_RADIUS
	m.bottom_radius = DISTRESS_BEAM_RADIUS
	m.height = DISTRESS_BEAM_HEIGHT
	m.cap_top = false
	m.cap_bottom = false
	m.radial_segments = 10
	beam.mesh = m
	beam.position = base + Vector3(0, DISTRESS_BEAM_HEIGHT * 0.5, 0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = Color(DISTRESS_COLOR, DISTRESS_BEAM_ALPHA)
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(beam)


# --- boulders ----------------------------------------------------------------------------------------

func _build_boulders() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 51
	# Blender boulders (tools/blender/flora.py), origin on the ground; procedural rocks as a fallback.
	var models := FloraScatter.load_model_meshes(BOULDER_MODEL)
	var sink := BOULDER_SINK if models.is_empty() else BOULDER_MODEL_SINK
	for v in ROCK_VARIANTS:
		if models.is_empty():
			var pm := ProcMeshes.rock(_env.world_seed + 60 + v, 1.0, 0.32)
			var shape := ConvexPolygonShape3D.new()
			shape.points = pm.points()
			_rock_shapes.append(shape)
			if _visual:
				_rock_meshes.append(pm.to_mesh())
		else:
			var mesh := models[v % models.size()]
			_rock_shapes.append(mesh.create_convex_shape(true, true))
			if _visual:
				_rock_meshes.append(mesh)
	var holder := Node3D.new()
	holder.name = "Boulders"
	_parent.add_child(holder)
	var half := _cfg.world_size * 0.5 - _cfg.rim_margin
	var placed := 0
	var attempts := 0
	while placed < _cfg.big_rock_count and attempts < _cfg.big_rock_count * 20:
		attempts += 1
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var s := rng.randf_range(_cfg.big_rock_scale.x, _cfg.big_rock_scale.y)
		var yaw := rng.randf() * TAU
		var v := rng.randi() % ROCK_VARIANTS
		if not _env.is_clear_for_decor(x, z, s + _cfg.clear_margin):
			continue
		# Not on cliff faces (it would hang in the air on the downhill side).
		if _env.get_normal_y(x, z) < BOULDER_MIN_NORMAL_Y:
			continue
		placed += 1
		var body := StaticBody3D.new()
		body.name = "Boulder_%d" % placed
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = Vector3(x, _env.get_height(x, z) - s * sink, z)
		body.rotation.y = yaw
		var cs := CollisionShape3D.new()
		cs.shape = _rock_shapes[v]
		cs.scale = Vector3.ONE * s
		body.add_child(cs)
		if _visual:
			var mi := MeshInstance3D.new()
			mi.mesh = _rock_meshes[v]
			mi.material_override = _mats.rock if models.is_empty() else _mats.stone
			mi.scale = Vector3.ONE * s
			mi.visibility_range_end = 400.0
			body.add_child(mi)
		holder.add_child(body)
