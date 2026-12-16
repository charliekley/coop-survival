class_name TerrainBuilder
extends RefCounted
## Builds terrain collision (always) and chunked, LOD'd visual meshes (clients only).

## The sampled height grid (see sample_heights), kept for other builders' slope queries.
var heights: PackedFloat32Array = PackedFloat32Array()

var _cfg: EnvironmentConfig
var _hi: Array[MeshInstance3D] = []
var _lo: Array[MeshInstance3D] = []


## Vertices per side of the height grid.
static func grid_size(cfg: EnvironmentConfig) -> int:
	return int(cfg.world_size / cfg.cell_size) + 1


## The terrain height grid (row-major, z rows), sampled from env.get_height.
static func sample_heights(env: GameEnvironment) -> PackedFloat32Array:
	var cfg := env.config
	var n := grid_size(cfg)
	var half := cfg.world_size * 0.5
	var out := PackedFloat32Array()
	out.resize(n * n)
	for zi in n:
		if zi % 8 == 0:
			env.report_loading(0.13 + 0.19 * zi / n)
		for xi in n:
			out[zi * n + xi] = env.get_height(-half + xi * cfg.cell_size, -half + zi * cfg.cell_size)
	return out


## Samples the heightmap once, creates the collision body and (unless headless) the chunk meshes.
## Must run after the environment's BiomeMap is set up: vertex colours carry its weights.
func build(env: GameEnvironment, parent: Node3D, material: Material) -> void:
	_cfg = env.config
	var n := grid_size(_cfg)
	heights = sample_heights(env)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	var shape := HeightMapShape3D.new()
	shape.map_width = n
	shape.map_depth = n
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(_cfg.cell_size, 1.0, _cfg.cell_size)
	body.add_child(cs)
	parent.add_child(body)
	if DisplayServer.get_name() == "headless" or material == null:
		return
	var chunks := Node3D.new()
	chunks.name = "TerrainChunks"
	parent.add_child(chunks)
	var per_chunk := (n - 1) / _cfg.chunks_per_side
	for cz in _cfg.chunks_per_side:
		for cx in _cfg.chunks_per_side:
			env.report_loading(0.32 + 0.19 * (cz + float(cx) / _cfg.chunks_per_side) / _cfg.chunks_per_side)
			var hi := _chunk_mesh(env, heights, n, cx * per_chunk, cz * per_chunk, per_chunk, 1)
			var lo := _chunk_mesh(env, heights, n, cx * per_chunk, cz * per_chunk, per_chunk, _cfg.lod_step)
			_hi.append(_instance(chunks, hi, material, "Chunk_%d_%d" % [cx, cz], true))
			_lo.append(_instance(chunks, lo, material, "ChunkLod_%d_%d" % [cx, cz], false))
	set_lod_distance(_cfg.lod_distance)


func set_lod_distance(distance: float) -> void:
	for mi: MeshInstance3D in _hi:
		mi.visibility_range_end = distance
	for mi: MeshInstance3D in _lo:
		mi.visibility_range_begin = distance


func _instance(parent: Node3D, mesh: ArrayMesh, material: Material, node_name: String, shadows: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	# Double-sided: slopes facing away from a low sun must still block it, otherwise only the
	# chunk skirts cast and draw thin winding shadow lines across the valleys.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _chunk_mesh(env: GameEnvironment, grid: PackedFloat32Array, n: int, i0: int, j0: int, cells: int, step: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, chunk_arrays(env, grid, n, i0, j0, cells, step))
	return mesh


## Surface arrays of one chunk (grid cells i0..i0+cells, j0..j0+cells, every `step` cells) plus skirts.
## Vertex colour: R = 0 (unused; routes are not drawn), G/B/A = grove/badlands/barrens soft blend weights
## (GameEnvironment.get_biome_blend; see terrain.gdshader).
static func chunk_arrays(env: GameEnvironment, grid: PackedFloat32Array, n: int, i0: int, j0: int, cells: int, step: int) -> Array:
	var cfg := env.config
	var half := cfg.world_size * 0.5
	var quads := cells / step
	var side := quads + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	for zq in side:
		for xq in side:
			var gi := i0 + xq * step
			var gj := j0 + zq * step
			var wx := -half + gi * cfg.cell_size
			var wz := -half + gj * cfg.cell_size
			verts.append(Vector3(wx, grid[gj * n + gi], wz))
			# Full-resolution normals on every LOD, so a distant chunk shades like its detailed neighbour
			# (no visible seam where the LODs meet).
			var hl := grid[gj * n + maxi(gi - 1, 0)]
			var hr := grid[gj * n + mini(gi + 1, n - 1)]
			var hd := grid[maxi(gj - 1, 0) * n + gi]
			var hu := grid[mini(gj + 1, n - 1) * n + gi]
			normals.append(Vector3(hl - hr, 2.0 * cfg.cell_size, hd - hu).normalized())
			var bw := env.get_biome_blend(wx, wz)
			colors.append(Color(0.0, bw.y, bw.z, bw.w))
			uvs.append(Vector2(wx, wz))
	var indices := PackedInt32Array()
	for zq in quads:
		for xq in quads:
			var a := zq * side + xq
			indices.append_array(PackedInt32Array([a, a + 1, a + side, a + 1, a + side + 1, a + side]))
	# Skirts hide cracks between neighbouring chunks of different LOD.
	var skirt := Vector3(0.0, -cfg.skirt_depth, 0.0)
	var edges: Array[PackedInt32Array] = []
	var top := PackedInt32Array()
	var bottom := PackedInt32Array()
	var left := PackedInt32Array()
	var right := PackedInt32Array()
	for k in side:
		top.append(k)
		bottom.append(quads * side + k)
		left.append(k * side)
		right.append(k * side + quads)
	edges.append_array([top, bottom, left, right])
	for e in edges.size():
		var line := edges[e]
		var base := verts.size()
		for idx: int in line:
			verts.append(verts[idx] + skirt)
			normals.append(normals[idx])
			colors.append(colors[idx])
			uvs.append(uvs[idx])
		# top and right edges face outward with this winding; bottom/left need the flip.
		var flip := e == 1 or e == 2
		for k in line.size() - 1:
			var p0 := line[k]
			var p1 := line[k + 1]
			var q0 := base + k
			var q1 := base + k + 1
			if flip:
				indices.append_array(PackedInt32Array([p0, p1, q0, p1, q1, q0]))
			else:
				indices.append_array(PackedInt32Array([p0, q0, p1, p1, q0, q1]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
