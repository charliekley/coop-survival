class_name PoiBuilder
extends RefCounted
## Builds the hand-placed landmarks: Meridian wreck, escape pod, cave grotto, artifact ring,
## aft section wreck, boulders.
## Collision (layer 1) is always built (deterministic, from CPU-side ProcMesh data); meshes, lights
## and particles only on clients.

const HULL_OFFSET: Vector3 = Vector3(-13.0, 2.2, -9.0)
const HULL_YAW_DEG: float = 28.0
## Rolled so the skin roofs the section and the tear opens low on the side facing the crash.
const HULL_ROLL_DEG: float = -72.0
const HULL_PITCH_DEG: float = 6.0
const NACELLE_OFFSET: Vector3 = Vector3(-3.0, 0.9, -18.0)
const NACELLE_YAW_DEG: float = -40.0
const NACELLE_ROLL_DEG: float = 12.0
const NACELLE_PITCH_DEG: float = -8.0
const WRECK_HULL_MODEL: String = "res://assets/models/props/wreck_hull.glb"
const WRECK_NACELLE_MODEL: String = "res://assets/models/props/wreck_nacelle.glb"
const WRECK_FIN_MODEL: String = "res://assets/models/props/wreck_fin.glb"
const WRECK_CRATE_MODEL: String = "res://assets/models/props/wreck_crate.glb"
const WRECK_PLATE_MODEL: String = "res://assets/models/props/wreck_plate.glb"
const WRECK_CABLES_MODEL: String = "res://assets/models/props/wreck_cables.glb"
## Broken fin at the far end of the furrow: offset from crash_site, yaw, lean and how deep the root sits.
const FIN_OFFSET: Vector3 = Vector3(-25.0, 0.0, -15.0)
const FIN_YAW_DEG: float = 55.0
const FIN_TILT_DEG: float = 62.0
const FIN_SINK: float = 0.6
## Cargo crates: (x, z offset from crash_site, yaw degrees); variants alternate intact / burst.
const CRATE_SPOTS: Array[Vector3] = [Vector3(2.0, -12.0, 20.0), Vector3(16.0, 4.0, -35.0), Vector3(-16.0, 14.0, 70.0), Vector3(4.0, -14.5, 75.0)]
const CRATE_VARIANTS: int = 2
## Collision box of a crate (matches tools/blender/wreckage.py CRATE_SIZE).
const CRATE_SIZE: Vector3 = Vector3(1.6, 1.0, 1.05)
## Cable bundles spilled from the hull: (x, z offset, yaw degrees).
const CABLE_SPOTS: Array[Vector3] = [Vector3(-7.0, -5.0, 30.0), Vector3(-9.0, -13.0, -60.0), Vector3(-1.0, -15.0, 110.0)]
const CABLE_VARIANTS: int = 2
const PLATE_VARIANTS: int = 4
## Scattered hull plates: ring around the crash (metres / fraction of the flat radius), lean, sink.
const PANEL_MIN_DIST: float = 7.0
const PANEL_MAX_FRACTION: float = 0.9
const PANEL_TILT: float = 0.15
const PANEL_SINK: float = 0.05
## Crashed escape pod (model: tools/blender/pod.py, terrain: GameEnvironment._pod_crater). Spots are in
## the pod's level ground frame: (s, t) = metres along +X (back down the skid furrow) and +Z (out of the
## hatch) from the pod centre.
const POD_DEBRIS_MODEL: String = "res://assets/models/props/pod_debris.glb"
## Loose debris: [variant, s, t, yaw degrees].
const POD_DEBRIS: Array[Array] = [
	["ShieldChunk", 6.0, -0.9, 25.0], ["ChuteLid", 8.0, 4.4, 0.0], ["Panel", 2.6, -4.9, 70.0],
	["FusedGlass", 3.0, 3.5, 0.0], ["FusedGlass", 7.5, 1.2, 40.0], ["FusedGlass", -3.6, 3.2, 110.0],
	["FusedGlass", 13.5, -0.6, 200.0], ["Clods", 5.5, 4.6, 0.0], ["Clods", 10.0, -4.4, 60.0],
	["Clods", 14.5, 3.9, 120.0], ["Clods", -6.8, 1.0, 30.0], ["Clods", -6.2, -3.4, 200.0],
	["Clods", -6.6, 4.4, 300.0], ["Clods", 18.5, -2.8, 80.0], ["Clods", 3.8, -5.6, 150.0],
]
## The work lamp knocked onto the dirt beside the ramp, aimed back at the hatch (lens offset and aim
## direction in its model frame: tools/blender/pod.py debris_work_light).
const POD_WORK_LIGHT: Vector2 = Vector2(-2.0, 5.0)
const POD_WORK_LIGHT_TARGET: Vector3 = Vector3(0.0, 1.6, 2.2)
const WORK_LIGHT_LENS: Vector3 = Vector3(0.035, 0.21, 0.13)
const WORK_LIGHT_AIM: Vector3 = Vector3(0.247, 0.299, 0.921)
## Burnt ground: [s, t, length along s, width, ...]; drawn as terrain-hugging scorch.gdshader patches.
const POD_SCORCH: Array[Vector4] = [Vector4(0.5, 0.0, 12.0, 10.0), Vector4(10.0, 0.0, 18.0, 5.5), Vector4(-4.5, -1.0, 5.0, 7.0)]
const POD_SCORCH_GRID: int = 14
## The torn drogue chute dragged out behind the pod: canopy centre (s, t), radii (along s, along t),
## where its lines gather on the ground, and the riser anchor on the hull (pod model frame, pod.py).
const CHUTE_CENTRE: Vector2 = Vector2(12.5, 1.0)
const CHUTE_RADII: Vector2 = Vector2(4.6, 3.3)
const CHUTE_CONFLUENCE: Vector2 = Vector2(5.2, 0.4)
const CHUTE_ANCHOR: Vector3 = Vector3(2.66, 0.75, -1.6)
## Canopy mesh: rings, gores, lift off the ground, fold height, how much the pod-side skirt is gathered.
const CHUTE_RINGS: int = 9
const CHUTE_GORES: int = 18
const CHUTE_LIFT: float = 0.08
const CHUTE_FOLD: float = 0.16
const CHUTE_GATHER: float = 0.5
const CHUTE_LINE_WIDTH: float = 0.025
const CHUTE_LINE_STEPS: int = 8
const CHUTE_ORANGE: Color = Livery.ORANGE
const CHUTE_WHITE: Color = Livery.CERAMIC
const CHUTE_DIRT: Color = Color(0.3, 0.26, 0.22)
const CHUTE_LINE_COLOR: Color = Color(0.75, 0.74, 0.7)
## Thin smoke wisp from the broken heat shield (pod model frame), only for the first world seconds.
const POD_SMOKE_POS: Vector3 = Vector3(2.9, 0.2, -0.46)
const POD_SMOKE_AMOUNT: int = 8
const POD_SMOKE_SIZE: float = 0.45
const POD_SMOKE_SECONDS: float = 2400.0
const POD_SMOKE_CHECK_S: float = 5.0
## Scorch quads sit this far above the ground, each one a little higher than the last (no z-fighting).
const SCORCH_LIFT: float = 0.04
const SCORCH_LAYER: float = 0.002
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
	var first_child := parent.get_child_count()
	_build_wreck()
	_build_pod()
	_build_cave()
	_build_artifact_site()
	_build_aft_section()
	_build_boulders()
	if _visual:
		_cull_small_decor(parent.get_children().slice(first_child))


## Small POI decor (debris, panels, crystals, scorch marks) gets size-based draw distances that follow
## the graphics preset (DetailCulling); hull sections and the pod are big enough to stay unlimited.
func _cull_small_decor(nodes: Array[Node]) -> void:
	DetailCulling.connect_preset(_env, nodes)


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
	# Torn mid-fuselage section lying on its side, half buried (model axis = local +Z).
	var hull_basis := Basis(Vector3.UP, deg_to_rad(HULL_YAW_DEG)) \
		* Basis(Vector3.BACK, deg_to_rad(HULL_ROLL_DEG)) * Basis(Vector3.RIGHT, deg_to_rad(HULL_PITCH_DEG))
	_prop(WRECK_HULL_MODEL, Transform3D(hull_basis, crash + HULL_OFFSET), "WreckHull", body)
	if _visual:
		var liner := Node3D.new()
		liner.name = "RupturedLiner"
		liner.transform = Transform3D(hull_basis,crash+HULL_OFFSET)
		_parent.add_child(liner)
		SalvageModel.new().attach(liner,"hull_liner")
	var interior := WreckInterior.new()
	interior.transform = WreckInterior.frame(_env)
	interior.build(_visual)
	_parent.add_child(interior)
	# Burnt-out engine nacelle, nose down in the dirt.
	var nac_basis := Basis(Vector3.UP, deg_to_rad(NACELLE_YAW_DEG)) * Basis(Vector3.BACK, deg_to_rad(NACELLE_ROLL_DEG)) \
		* Basis(Vector3.RIGHT, deg_to_rad(NACELLE_PITCH_DEG))
	_prop(WRECK_NACELLE_MODEL, Transform3D(nac_basis, crash + NACELLE_OFFSET), "WreckNacelle", body)
	# A wing fin snapped off at the end of the furrow, its root buried.
	var fin_pos := _ground(crash + FIN_OFFSET) + Vector3.DOWN * FIN_SINK
	var fin_basis := Basis(Vector3.UP, deg_to_rad(FIN_YAW_DEG)) * Basis(Vector3.RIGHT, deg_to_rad(FIN_TILT_DEG))
	_prop(WRECK_FIN_MODEL, Transform3D(fin_basis, fin_pos), "WreckFin", body)
	# Cargo crates thrown clear (box collision; burst ones are low enough to step over the lid).
	for i in CRATE_SPOTS.size():
		var spot: Vector3 = CRATE_SPOTS[i]
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(spot.z)), _ground(crash + Vector3(spot.x, 0.0, spot.y)))
		var variant := "V%d" % (i % CRATE_VARIANTS)
		_prop(WRECK_CRATE_MODEL, xf, "WreckCrate_%d" % i, null, variant)
		var shape := BoxShape3D.new()
		shape.size = CRATE_SIZE
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = xf * Transform3D(Basis.IDENTITY, Vector3.UP * CRATE_SIZE.y * 0.5)
		body.add_child(cs)
	_light(crash + HULL_OFFSET + Vector3(0, 0.8, 0), Color(1.0, 0.4, 0.15), 2.0, 9.0, "WreckWarningLight")
	if _visual:
		_build_scorch(crash)
		_scatter_panels(crash)
		for i in CABLE_SPOTS.size():
			var c: Vector3 = CABLE_SPOTS[i]
			_prop(WRECK_CABLES_MODEL, Transform3D(Basis(Vector3.UP, deg_to_rad(c.z)), _ground(crash + Vector3(c.x, 0.0, c.y))),
				"WreckCables_%d" % i, null, "V%d" % (i % CABLE_VARIANTS))
		_smoke(crash + HULL_OFFSET + Vector3(0.0, 3.0, 0.0), "SmokeHull")
		_smoke(crash + NACELLE_OFFSET + Vector3(0.0, 1.5, 0.0), "SmokeNacelle")


## Places a prop model (PropModel contract): its "Collision" object goes into `body` when given (and
## found), the rest is drawn on clients. `variant` = one object of a multi-variant .glb ("" = all).
func _prop(path: String, xf: Transform3D, node_name: String, body: StaticBody3D, variant: String = "") -> void:
	if body != null:
		var shape := PropModel.collision_shape(path)
		if shape != null:
			var cs := CollisionShape3D.new()
			cs.name = node_name + "Collision"
			cs.shape = shape
			cs.transform = xf
			body.add_child(cs)
	if not _visual:
		return
	var meshes := PropModel.load_meshes(path)
	if meshes.is_empty():
		push_warning("PoiBuilder: no prop model at %s" % path)
		return
	var holder := Node3D.new()
	holder.name = node_name
	holder.transform = xf
	_parent.add_child(holder)
	for mesh_name: String in meshes:
		if mesh_name == PropModel.COLLISION_MESH or (variant != "" and mesh_name != variant):
			continue
		var mi := MeshInstance3D.new()
		mi.name = mesh_name
		mi.mesh = meshes[mesh_name]
		if mesh_name == PropModel.GLASS_MESH:
			mi.material_override = PropModel.glass_material()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.material_override = PropModel.material()
			mi.set_instance_shader_parameter(PropModel.GROUND_OFFSET_PARAM, xf.origin.y - _env.get_height(xf.origin.x, xf.origin.z))
		holder.add_child(mi)


func _scatter_panels(crash: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 11
	var pod := _env.get_poi("pod")
	for i in _cfg.wreck_panel_count:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(PANEL_MIN_DIST, _cfg.crash_flat_radius * PANEL_MAX_FRACTION)
		var p := crash + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
		var yaw := rng.randf() * TAU
		var tilt := rng.randf_range(-PANEL_TILT, PANEL_TILT)
		var variant := rng.randi() % PLATE_VARIANTS
		if Vector2(p.x, p.z).distance_to(Vector2(pod.x, pod.z)) < _cfg.pod_clear_radius:
			continue
		# Keep loose sheet metal out of the scanner's line of sight.
		var obstructs := false
		for entry: Dictionary in ScanProps.LAYOUT:
			if entry.poi == "crash_site" and Vector2(p.x - crash.x, p.z - crash.z).distance_to(entry.off) < 3.2:
				obstructs = true
				break
		if obstructs:
			continue
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, tilt)
		_prop(WRECK_PLATE_MODEL, Transform3D(basis, _ground(p) + Vector3.DOWN * PANEL_SINK), "Panel_%d" % i, null, "V%d" % variant)


func _build_scorch(crash: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 21
	var y := _cfg.crash_flat_height + SCORCH_LIFT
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
		_scorch_patch(Vector3(pos.x, y + SCORCH_LAYER * i, pos.z), patches[i][1], patches[i][2], "Scorch_%d" % i)


## A soft burnt patch on the ground (scorch.gdshader quad); `pos.y` is used as given when it is
## finite, else the terrain height there.
func _scorch_patch(pos: Vector3, size: Vector2, yaw: float, node_name: String) -> void:
	var quad := PlaneMesh.new()
	quad.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = quad
	mi.material_override = _mats.scorch
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation.y = yaw
	_parent.add_child(mi)


## Smoke column (`size` scales the puffs and their rise; returns the emitter).
func _smoke(pos: Vector3, node_name: String, amount: int = SMOKE_AMOUNT, size: float = 1.0) -> GPUParticles3D:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(0.25, 0.23, 0.27, 0.0), Color(0.3, 0.28, 0.32, 0.55), Color(0.35, 0.33, 0.38, 0.0)])
	gradient.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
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
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3.UP
	pmat.spread = 18.0
	pmat.initial_velocity_min = 0.8 * size
	pmat.initial_velocity_max = 1.6 * size
	pmat.gravity = Vector3(0.4, 0.3, 0.2) * size
	pmat.scale_min = 1.5 * size
	pmat.scale_max = 3.0 * size
	pmat.color_ramp = ramp
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.8 * size
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_texture = tex
	_mats.dim_at_night(qm)
	qm.particles_anim_h_frames = 1
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = amount
	p.lifetime = SMOKE_LIFETIME
	p.process_material = pmat
	p.draw_pass_1 = quad
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -2, -10), Vector3(20, 20, 20))
	p.add_to_group(GameEnvironment.PARTICLE_GROUP)
	_parent.add_child(p)
	return p


# --- escape pod --------------------------------------------------------------------------------------

func _build_pod() -> void:
	# The pod model's frame: on the ground under the cabin floor centre, tilted with the pod.
	var xf := _env.get_pod_transform() * Transform3D(Basis.IDENTITY, Vector3.DOWN * _cfg.pod_floor_height)
	var body := _body("PodBody")
	body.transform = xf
	var shape := PropModel.collision_shape(_cfg.pod_model)
	if shape == null:
		push_warning("PoiBuilder: no escape pod model at %s" % _cfg.pod_model)
		return
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	if not _visual:
		return
	var holder := Node3D.new()
	holder.name = "EscapePod"
	holder.transform = xf
	_parent.add_child(holder)
	var meshes := PropModel.load_meshes(_cfg.pod_model)
	for mesh_name: String in meshes:
		if mesh_name == PropModel.COLLISION_MESH:
			continue
		var mi := MeshInstance3D.new()
		mi.name = mesh_name
		mi.mesh = meshes[mesh_name]
		if mesh_name == PropModel.GLASS_MESH:
			mi.material_override = PropModel.glass_material()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.material_override = PropModel.material()
		holder.add_child(mi)
	var cabin := Node3D.new()
	cabin.name = "Cabin"
	cabin.position.y = _cfg.pod_floor_height
	holder.add_child(cabin)
	SalvageModel.new().attach(cabin, "cabin")
	(cabin.get_node("Salvage") as MeshInstance3D).visibility_range_end = 18.0
	var level := _pod_level_basis()
	for i in POD_DEBRIS.size():
		var d: Array = POD_DEBRIS[i]
		var p := _pod_spot(level, float(d[1]), float(d[2]))
		var yaw := atan2(level.z.x, level.z.z) + deg_to_rad(float(d[3]))
		_prop(POD_DEBRIS_MODEL, Transform3D(_ground_basis(p, yaw), p), "PodDebris_%d" % i, null, str(d[0]))
	# The work lamp on the dirt, turned to face the hatch; its spot light lives in PodLights.
	var lamp_at := _pod_spot(level, POD_WORK_LIGHT.x, POD_WORK_LIGHT.y)
	var target := _env.get_poi("pod") + level * POD_WORK_LIGHT_TARGET
	var to := target - lamp_at
	var aim_flat := Vector2(WORK_LIGHT_AIM.x, WORK_LIGHT_AIM.z)
	var lamp_yaw := atan2(to.x, to.z) - atan2(aim_flat.x, aim_flat.y)
	var lamp_xf := Transform3D(_ground_basis(lamp_at, lamp_yaw), lamp_at)
	_prop(POD_DEBRIS_MODEL, lamp_xf, "PodWorkLamp", null, "WorkLight")
	var lens := lamp_xf * WORK_LIGHT_LENS
	var spot := Transform3D(Basis.looking_at(target - lens), lens)
	var lights := PodLights.new()
	lights.setup(_env, xf.affine_inverse() * spot)
	holder.add_child(lights)
	for i in POD_SCORCH.size():
		var sc: Vector4 = POD_SCORCH[i]
		_draped_scorch(level, Vector2(sc.x, sc.y), Vector2(sc.z, sc.w), SCORCH_LIFT + SCORCH_LAYER * i, "PodScorch_%d" % i)
	_build_parachute(level, xf * CHUTE_ANCHOR)
	var smoke := _smoke(xf * POD_SMOKE_POS, "PodSmoke", POD_SMOKE_AMOUNT, POD_SMOKE_SIZE)
	_fade_out_smoke(smoke)


## The pod's yaw frame on level ground (+X down the furrow, +Z out of the hatch, +Y up).
func _pod_level_basis() -> Basis:
	var z := _env.get_pod_transform().basis.z
	return Basis(Vector3.UP, atan2(z.x, z.z))


## Ground point at (s, t) in the pod's level frame.
func _pod_spot(level: Basis, s: float, t: float) -> Vector3:
	return _ground(_env.get_poi("pod") + level.x * s + level.z * t)


## Basis standing on the terrain normal at `p`, turned `yaw` about it.
func _ground_basis(p: Vector3, yaw: float) -> Basis:
	var e := 0.5
	var n := Vector3(_env.get_height(p.x - e, p.z) - _env.get_height(p.x + e, p.z), 2.0 * e,
		_env.get_height(p.x, p.z - e) - _env.get_height(p.x, p.z + e)).normalized()
	var fwd := Basis(Vector3.UP, yaw).z
	var x := n.cross(fwd).normalized()
	return Basis(x, n, x.cross(n)).orthonormalized()


## A burnt patch that follows the ground (scorch.gdshader, UV 0..1 over the patch), in the pod frame.
func _draped_scorch(level: Basis, centre: Vector2, size: Vector2, lift: float, node_name: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := POD_SCORCH_GRID
	var pod := _env.get_poi("pod")
	for j in n + 1:
		for i in n + 1:
			var u := float(i) / n
			var v := float(j) / n
			var w := pod + level.x * (centre.x + (u - 0.5) * size.x) + level.z * (centre.y + (v - 0.5) * size.y)
			st.set_uv(Vector2(u, v))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(w.x, _cloth_ground(w.x, w.z) + lift, w.z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + n + 1)
			st.add_index(a + 1)
			st.add_index(a + n + 2)
			st.add_index(a + n + 1)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = _mats.scorch
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(mi)


## The torn drogue chute lying in the furrow behind the pod: a crumpled canopy of orange and white gores
## draped over the ground (one gore panel torn out, the pod-side skirt gathered up), its suspension
## lines running to a confluence on the dirt and the risers from there up to the hull.
func _build_parachute(level: Basis, anchor: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _env.world_seed + 71
	var pod := _env.get_poi("pod")
	var rings := CHUTE_RINGS
	var gores := CHUTE_GORES
	var torn_gore := rng.randi_range(2, gores - 3)
	var grid: Array[PackedVector3Array] = []
	var skirt := PackedVector3Array()
	for i in rings + 1:
		var row := PackedVector3Array()
		var f := (float(i) + 0.6) / (rings + 0.6)
		for g in gores:
			var a := TAU * g / gores
			var dir := Vector2(cos(a), sin(a))
			# Dragged: the skirt on the pod side (-s) is pulled in toward the lines.
			var gather := 1.0 - CHUTE_GATHER * maxf(0.0, -dir.x) * f
			var ragged := 1.0 + (rng.randf_range(-0.08, 0.04) if i == rings else 0.0)
			var s := CHUTE_CENTRE.x + dir.x * CHUTE_RADII.x * f * gather * ragged
			var t := CHUTE_CENTRE.y + dir.y * CHUTE_RADII.y * f * gather * ragged
			var w := pod + level.x * s + level.z * t
			var fold := absf(sin(a * gores * 0.5)) * CHUTE_FOLD * f + rng.randf() * CHUTE_FOLD * 0.4
			fold += maxf(0.0, -dir.x) * (1.0 - f * 0.5) * CHUTE_FOLD * 1.5 * f
			row.append(Vector3(w.x, _cloth_ground(w.x, w.z) + CHUTE_LIFT + fold, w.z))
		grid.append(row)
		if i == rings:
			skirt = row
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings:
		for g in gores:
			if g == torn_gore and i * 2 >= rings:
				continue
			var g2 := (g + 1) % gores
			var col := CHUTE_ORANGE if g % 2 == 0 else CHUTE_WHITE
			col = col.lerp(CHUTE_DIRT, clampf(float(i) / rings - 0.5, 0.0, 0.5) + rng.randf() * 0.15)
			var quad := [grid[i][g], grid[i][g2], grid[i + 1][g2], grid[i + 1][g]]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.add_vertex(quad[k])
	st.generate_normals()
	var cloth := StandardMaterial3D.new()
	cloth.vertex_color_use_as_albedo = true
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.roughness = 0.95
	var canopy := MeshInstance3D.new()
	canopy.name = "PodChute"
	canopy.mesh = st.commit()
	canopy.material_override = cloth
	_parent.add_child(canopy)
	# Suspension lines on the ground, then the risers up to the hull.
	var lines := SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_TRIANGLES)
	var conf := pod + level.x * CHUTE_CONFLUENCE.x + level.z * CHUTE_CONFLUENCE.y
	conf.y = _env.get_height(conf.x, conf.z) + CHUTE_LIFT
	for g in range(0, gores, 2):
		var pts := PackedVector3Array()
		for k in CHUTE_LINE_STEPS + 1:
			var p := skirt[g].lerp(conf, float(k) / CHUTE_LINE_STEPS)
			pts.append(skirt[g] if k == 0 else Vector3(p.x, _cloth_ground(p.x, p.z) + CHUTE_LIFT * 0.6, p.z))
		_ribbon(lines, pts)
	for k in 3:
		var side := level.z * (float(k) - 1.0) * 0.08
		var pts := PackedVector3Array()
		for j in CHUTE_LINE_STEPS + 1:
			var f := float(j) / CHUTE_LINE_STEPS
			var p := conf.lerp(anchor + side, f)
			var ground := _cloth_ground(p.x, p.z) + CHUTE_LIFT
			pts.append(Vector3(p.x, maxf(ground, p.y - sin(f * PI) * 0.4), p.z))
		_ribbon(lines, pts, 2.0)
	lines.generate_normals()
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = CHUTE_LINE_COLOR
	line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	line_mat.roughness = 0.9
	var lmi := MeshInstance3D.new()
	lmi.name = "PodChuteLines"
	lmi.mesh = lines.commit()
	lmi.material_override = line_mat
	lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parent.add_child(lmi)


## Ground height for cloth lying on the terrain: the higher of the true height and the terrain mesh's
## (bilinear over its grid), so the drawn ground never pokes through.
func _cloth_ground(x: float, z: float) -> float:
	var cell := _cfg.cell_size
	var gx := floorf(x / cell) * cell
	var gz := floorf(z / cell) * cell
	var tx := (x - gx) / cell
	var tz := (z - gz) / cell
	var a := lerpf(_env.get_height(gx, gz), _env.get_height(gx + cell, gz), tx)
	var b := lerpf(_env.get_height(gx, gz + cell), _env.get_height(gx + cell, gz + cell), tx)
	return maxf(_env.get_height(x, z), lerpf(a, b, tz))


## Two crossed thin strips along `pts` (reads as a cord from any side), `scale` x CHUTE_LINE_WIDTH wide.
func _ribbon(st: SurfaceTool, pts: PackedVector3Array, scale: float = 1.0) -> void:
	var hw := CHUTE_LINE_WIDTH * 0.5 * scale
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var d := (b - a).normalized()
		var side := d.cross(Vector3.UP).normalized() * hw
		var up := side.cross(d).normalized() * hw
		for o: Vector3 in [side, up]:
			for v: Vector3 in [a - o, a + o, b + o, a - o, b + o, b - o]:
				st.add_vertex(v)


## The pod's smoke wisp stops once the world is POD_SMOKE_SECONDS old (checked now and then).
func _fade_out_smoke(smoke: GPUParticles3D) -> void:
	var check := func() -> void:
		if is_instance_valid(smoke):
			smoke.emitting = _env.get_world_clock() < POD_SMOKE_SECONDS
	check.call()
	var timer := Timer.new()
	timer.name = "PodSmokeTimer"
	timer.wait_time = POD_SMOKE_CHECK_S
	timer.autostart = true
	timer.timeout.connect(check)
	smoke.add_child(timer)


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
		var c := Livery.STONE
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
		cols.append(Livery.DARK_PAINT.lerp(Livery.CERAMIC_SHADE, sin(t * PI)))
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
	var bell_cols := PackedColorArray([Livery.DARK_METAL, Livery.STEEL, Livery.DARK_PAINT, Livery.DARK_METAL])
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
			_rock_shapes.append(RockScatter.convex_hull(mesh))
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
