class_name GrassField
extends Node3D
## Dense thin ground cover around the camera (clients only; no collision, no networking).
##
## A pool of chunk MultiMeshInstance3Ds (GrassConfig.chunk_size, one draw call each, frustum-culled
## whole) is moved over the world-aligned chunk grid around the camera; every chunk shares one of two
## MultiMeshes (dense near the camera, sparse further out) whose instances are a fixed lattice, so blades
## stay put in world space. `grass.gdshader` does the rest on the GPU from two textures: the terrain
## height grid and the GrassMask (density + biome weights). The graphics preset sets density, radius and
## shadows (`set_quality`); Low keeps it light.

## Camera movement (m) before the chunks are re-assigned.
const REASSIGN_STEP: float = 1.0
## Dense chunks thin out to the sparse density over this share of the near radius.
const LOD_BAND_FRACTION: float = 0.5

var config: GrassConfig
var mask: GrassMask = GrassMask.new()
## Current preset values (radius 0 or density 0 = off).
var radius: float = 0.0
var density: float = 0.0
var shadows: bool = false

var _env: GameEnvironment
var _mats: EnvMaterials
var _heights: PackedFloat32Array
var _mesh: ArrayMesh
var _far_mesh: ArrayMesh
var _dense: MultiMesh
var _sparse: MultiMesh
var _dense_mat: ShaderMaterial
var _sparse_mat: ShaderMaterial
var _mask_img: Image
var _mask_tex: ImageTexture
var _height_tex: ImageTexture
var _pool: Array[MultiMeshInstance3D] = []
## Vector2i chunk -> Vector2 (min, max) terrain height inside it.
var _chunk_heights: Dictionary = {}
var _last_cam: Vector3 = Vector3.INF
var _wear_timer: float = 0.0
## entity_id -> Vector2 (x, z) of foundations and field shelters that cleared the grass.
var _foundations: Dictionary = {}
var _building: BuildService


## Bakes the mask and textures; `tufts` = (x, z, scale) of flora bases (FloraScatter.base_points).
func setup(env: GameEnvironment, heights: PackedFloat32Array, mats: EnvMaterials, cfg: GrassConfig,
		tufts: PackedVector3Array = PackedVector3Array()) -> void:
	name = "Grass"
	_env = env
	_mats = mats
	_heights = heights
	config = cfg
	mask.build(env, heights, cfg, tufts)
	_mask_img = mask.to_image()
	_mask_tex = ImageTexture.create_from_image(_mask_img)
	var n := TerrainBuilder.grid_size(env.config)
	_height_tex = ImageTexture.create_from_image(GrassMask.height_image(heights, n))
	mats.set_ground_maps(_height_tex, n, env.config.cell_size, _mask_tex, mask.size, mask.cell, env.config.world_size * 0.5)
	_mesh = make_clump_mesh(cfg.blades_per_clump, cfg.blade_segments, env.world_seed)
	_far_mesh = make_clump_mesh(cfg.blades_per_clump, mini(cfg.blade_segments, cfg.distant_segments), env.world_seed)
	_dense_mat = mats.grass_material(cfg)
	_sparse_mat = mats.grass_material(cfg)
	_sparse_mat.set_shader_parameter("sparse", true)
	_connect_building()


## Graphics preset: density 0..1 (clump spacing = near_spacing / sqrt(density)), radius (m), shadows.
func set_quality(p_density: float, p_radius: float, p_shadows: bool) -> void:
	density = p_density
	radius = p_radius
	shadows = p_shadows
	if not is_active():
		for mmi in _pool:
			mmi.visible = false
		return
	var k := lattice_side(config, density)
	_build_lattices(k)
	var near := radius * config.near_fraction
	for m: ShaderMaterial in [_dense_mat, _sparse_mat]:
		m.set_shader_parameter("spacing", config.chunk_size / float(k))
		m.set_shader_parameter("radius", radius)
		m.set_shader_parameter("lod_radius", near)
		m.set_shader_parameter("lod_band", near * LOD_BAND_FRACTION)
		m.set_shader_parameter("sparse_factor", float(config.sparse_factor))
	for mmi in _pool:
		mmi.multimesh = null
	_last_cam = Vector3.INF


func is_active() -> bool:
	return density > 0.0 and radius > 0.0 and _mesh != null


## Clumps per chunk side of the dense lattice at this preset density.
static func lattice_side(cfg: GrassConfig, p_density: float) -> int:
	var spacing := cfg.near_spacing / sqrt(maxf(p_density, 0.01))
	return maxi(1, roundi(cfg.chunk_size / spacing))


## Chunks drawn around a camera at `cam` (x, z): Vector3i(chunk x, chunk z, 1 = dense / 0 = sparse).
static func plan_chunks(cfg: GrassConfig, cam: Vector2, p_radius: float) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var c := cfg.chunk_size
	var near := p_radius * cfg.near_fraction
	for j in range(floori((cam.y - p_radius) / c), floori((cam.y + p_radius) / c) + 1):
		for i in range(floori((cam.x - p_radius) / c), floori((cam.x + p_radius) / c) + 1):
			var dx := maxf(maxf(i * c - cam.x, cam.x - (i + 1) * c), 0.0)
			var dz := maxf(maxf(j * c - cam.y, cam.y - (j + 1) * c), 0.0)
			var d := Vector2(dx, dz).length()
			if d < p_radius:
				out.append(Vector3i(i, j, 1 if d < near else 0))
	return out


## Worst-case grass instances (clumps) around one camera for a preset, and the chunk count (draw calls
## before frustum culling): {"instances", "chunks", "triangles"}.
static func budget(cfg: GrassConfig, p_density: float, p_radius: float) -> Dictionary:
	var out := {"instances": 0, "chunks": 0, "triangles": 0}
	if p_density <= 0.0 or p_radius <= 0.0:
		return out
	var k := lattice_side(cfg, p_density)
	var ks := maxi(1, k / cfg.sparse_factor)
	for off: Vector2 in [Vector2(0.5, 0.5), Vector2(0.01, 0.01), Vector2(0.99, 0.5)]:
		var plan := plan_chunks(cfg, off * cfg.chunk_size, p_radius)
		var n := 0
		var tris := 0
		for p: Vector3i in plan:
			var segments := cfg.blade_segments if p.z == 1 else mini(cfg.blade_segments, cfg.distant_segments)
			tris += (k * k if p.z == 1 else ks * ks) * cfg.blades_per_clump * (segments * 2 - 1)
			n += k * k if p.z == 1 else ks * ks
		out["triangles"] = maxi(int(out["triangles"]), tris)
		if n > int(out["instances"]):
			out["instances"] = n
			out["chunks"] = plan.size()
	return out


## One clump: `blades` blades of `segments` quads (the last one a triangle), roots on a unit disc.
## See grass.gdshader for the vertex contract.
static func make_clump_mesh(blades: int, segments: int, world_seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 977
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for b in blades:
		# Sunflower spiral: even spread, the first blade in the middle.
		var r := sqrt((float(b) + 0.5) / float(blades)) if blades > 1 else 0.0
		var a := float(b) * 2.39996
		var root := Vector2(cos(a), sin(a)) * r
		var rand := rng.randf()
		var yaw := rng.randf()
		var rand2 := rng.randf()
		var base := verts.size()
		for s in segments:
			var t := float(s) / float(segments)
			for side: float in [-1.0, 1.0]:
				verts.append(Vector3(root.x, t, root.y))
				uvs.append(Vector2(side, rand))
				uv2s.append(Vector2(yaw, rand2))
				normals.append(Vector3.UP)
		verts.append(Vector3(root.x, 1.0, root.y))
		uvs.append(Vector2(0.0, rand))
		uv2s.append(Vector2(yaw, rand2))
		normals.append(Vector3.UP)
		for s in segments - 1:
			var i0 := base + s * 2
			indices.append_array(PackedInt32Array([i0, i0 + 1, i0 + 2, i0 + 1, i0 + 3, i0 + 2]))
		var last := base + (segments - 1) * 2
		indices.append_array(PackedInt32Array([last, last + 1, last + 2]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _new_lattice(mesh: ArrayMesh, side: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = side * side
	return mm


## The sparse lattice is a strict subset of the dense lattice, even at odd preset sizes.
## INSTANCE_CUSTOM.r tells the shader which clumps survive the handover.
func _build_lattices(k: int) -> void:
	var ks := maxi(1, k / config.sparse_factor)
	_dense = _new_lattice(_mesh, k)
	_sparse = _new_lattice(_far_mesh, ks)
	var s := config.chunk_size / float(k)
	var retained := PackedByteArray()
	retained.resize(k)
	for i in ks:
		retained[floori((i + 0.5) * k / ks)] = 1
	var idx := 0
	for j in k:
		for i in k:
			var tr := Transform3D(Basis.IDENTITY, Vector3((i + 0.5) * s, 0.0, (j + 0.5) * s))
			var keep := retained[i] == 1 and retained[j] == 1
			_dense.set_instance_transform(j * k + i, tr)
			_dense.set_instance_custom_data(j * k + i, Color.WHITE if keep else Color.BLACK)
			if keep:
				_sparse.set_instance_transform(idx, tr)
				_sparse.set_instance_custom_data(idx, Color.WHITE)
				idx += 1


func _process(delta: float) -> void:
	if not is_active():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var pos := cam.global_position
	var vp_h := maxf(float(get_viewport().get_visible_rect().size.y), 1.0)
	var pix := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / (vp_h * get_viewport().scaling_3d_scale)
	for m: ShaderMaterial in [_dense_mat, _sparse_mat]:
		m.set_shader_parameter("view_origin", pos)
		m.set_shader_parameter("pixel_angle", pix)
	if pos.distance_to(_last_cam) > REASSIGN_STEP:
		_assign(pos)
	_wear_timer += delta
	if _wear_timer >= config.wear_refresh_s:
		_wear_timer = 0.0
		if _env.has_method(GrassMask.WEAR_METHOD):
			var hw := config.wear_window * 0.5
			_refresh(Rect2(pos.x - hw, pos.z - hw, hw * 2.0, hw * 2.0))


func _assign(pos: Vector3) -> void:
	_last_cam = pos
	var plan := plan_chunks(config, Vector2(pos.x, pos.z), radius)
	while _pool.size() < plan.size():
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Chunk%d" % _pool.size()
		add_child(mmi)
		_pool.append(mmi)
	var c := config.chunk_size
	for i in _pool.size():
		var mmi := _pool[i]
		if i >= plan.size():
			mmi.visible = false
			continue
		var p := plan[i]
		var dense := p.z == 1
		var mm := _dense if dense else _sparse
		if mmi.multimesh != mm:
			mmi.multimesh = mm
			mmi.material_override = _dense_mat if dense else _sparse_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and dense else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var hr := _height_range(Vector2i(p.x, p.y))
		var tall := config.height_max[config.height_max.max_axis_index()]
		mmi.position = Vector3(p.x * c, 0.0, p.y * c)
		mmi.custom_aabb = AABB(Vector3(-1.0, hr.x - 1.0, -1.0), Vector3(c + 2.0, hr.y - hr.x + tall + 2.0, c + 2.0))
		mmi.visible = true


## Min/max terrain height inside a chunk (cached; from the height grid).
func _height_range(chunk: Vector2i) -> Vector2:
	if _chunk_heights.has(chunk):
		return _chunk_heights[chunk]
	var cfg := _env.config
	var n := TerrainBuilder.grid_size(cfg)
	var half := cfg.world_size * 0.5
	var c := config.chunk_size
	var i0 := clampi(floori((chunk.x * c + half) / cfg.cell_size), 0, n - 1)
	var i1 := clampi(ceili(((chunk.x + 1) * c + half) / cfg.cell_size), 0, n - 1)
	var j0 := clampi(floori((chunk.y * c + half) / cfg.cell_size), 0, n - 1)
	var j1 := clampi(ceili(((chunk.y + 1) * c + half) / cfg.cell_size), 0, n - 1)
	var lo := INF
	var hi := -INF
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var h := _heights[j * n + i]
			lo = minf(lo, h)
			hi = maxf(hi, h)
	var r := Vector2(lo, hi) if lo <= hi else Vector2.ZERO
	_chunk_heights[chunk] = r
	return r


## Re-applies wear / keep-outs in `rect` and uploads the mask when anything changed.
func _refresh(rect: Rect2) -> void:
	if mask.refresh_rect(rect):
		mask.write_rect(_mask_img, rect)
		_mask_tex.update(_mask_img)


func _connect_building() -> void:
	var w := World.of(_env)
	if w == null or w.building == null:
		return
	_building = w.building
	_building.piece_placed.connect(_on_piece_placed)
	_building.piece_removed.connect(_on_piece_removed)
	var pieces := _building.get_pieces()
	for id: int in pieces:
		_on_piece_placed(id, str(pieces[id]))


func _on_piece_placed(entity_id: int, piece_id: String) -> void:
	var tent := piece_id == FieldShelter.PIECE_ID
	if (not tent and not _building.config.foundation_pieces.has(piece_id)) or _foundations.has(entity_id):
		return
	var o := _building.get_piece_transform(entity_id).origin
	_foundations[entity_id] = Vector2(o.x, o.z)
	var r := (FieldShelter.AIR_RADIUS if tent else _building.config.grid_size * 0.5 * sqrt(2.0)) + config.foundation_margin
	_upload(mask.add_keepout(o.x, o.z, r))


func _on_piece_removed(entity_id: int) -> void:
	if not _foundations.has(entity_id):
		return
	var p: Vector2 = _foundations[entity_id]
	_foundations.erase(entity_id)
	_upload(mask.remove_keepout(p.x, p.y))


## Bare ground under something the story put there (StorySites); `restore_spot` lets it grow back.
func clear_spot(x: float, z: float, radius: float) -> void:
	_upload(mask.add_keepout(x, z, radius))


func restore_spot(x: float, z: float) -> void:
	_upload(mask.remove_keepout(x, z))


func _upload(rect: Rect2) -> void:
	if rect.has_area():
		mask.write_rect(_mask_img, rect)
		_mask_tex.update(_mask_img)
