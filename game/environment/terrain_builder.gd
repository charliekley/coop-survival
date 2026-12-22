class_name TerrainBuilder
extends RefCounted
## Builds terrain collision (always) and chunked, LOD'd visual meshes (clients only).

## Physics layer "creature": in the player's mask, not in the masks of sight rays, building or animals' feelers.
const EDGE_GUARD_LAYER: int = 16

## Cells either way over which a crest is told from a gully, and how strongly.
const CREST_REACH: Array[int] = [2, 5, 9]
const CREST_GAIN: float = 0.8

## _soften_old_edge: metres into the raised edge where it starts and is complete, the
## slopes between which it sets in, reach (cells), slope of the
## shoulders, and frequency (per cell) of their unevenness.
const OLD_EDGE_RISE := Vector2(26.0, 38.0)
const OLD_EDGE_STEEP := Vector2(1.1, 1.7)
const OLD_EDGE_SPAN: int = 18
const OLD_EDGE_SLOPE: float = 0.85
const OLD_EDGE_FREQUENCY: float = 0.06

## The sampled height grid (see sample_heights), kept for other builders' slope queries.
var heights: PackedFloat32Array = PackedFloat32Array()
## What the chunks show: `heights`, except high on the edge of worlds from before terrain version 5.
var drawn: PackedFloat32Array = PackedFloat32Array()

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
	_add_edge_guard(parent)
	if DisplayServer.get_name() == "headless" or material == null:
		return
	var chunks := Node3D.new()
	chunks.name = "TerrainChunks"
	parent.add_child(chunks)
	var per_chunk := (n - 1) / _cfg.chunks_per_side
	drawn = heights if env.has_mountain_foot() else _soften_old_edge()
	for cz in _cfg.chunks_per_side:
		for cx in _cfg.chunks_per_side:
			env.report_loading(0.32 + 0.19 * (cz + float(cx) / _cfg.chunks_per_side) / _cfg.chunks_per_side)
			var last := _cfg.chunks_per_side - 1
			var on_edge := cx == 0 or cz == 0 or cx == last or cz == last
			var hi := _chunk_mesh(env, drawn, n, cx * per_chunk, cz * per_chunk, per_chunk, 1)
			var lo := _chunk_mesh(env, drawn, n, cx * per_chunk, cz * per_chunk, per_chunk, _cfg.edge_lod_step if on_edge else _cfg.lod_step)
			_hi.append(_instance(chunks, hi, material, "Chunk_%d_%d" % [cx, cz], true))
			_lo.append(_instance(chunks, lo, material, "ChunkLod_%d_%d" % [cx, cz], false))
	set_lod_distance(_cfg.lod_distance)


## Four invisible walls on the edge of the map. The rock stops walkers; this stops thruster packs and
## anyone who builds a way up. Only players collide with this layer; the horizon giant's sight ray does not.
func _add_edge_guard(parent: Node3D) -> void:
	var guard := StaticBody3D.new()
	guard.name = "EdgeGuard"
	guard.collision_layer = EDGE_GUARD_LAYER
	guard.collision_mask = 0
	var half := _cfg.world_size * 0.5
	var size := _cfg.edge_guard
	for dir: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var box := BoxShape3D.new()
		box.size = Vector3(size.y, size.x, size.y) + Vector3(absf(dir.z), 0.0, absf(dir.x)) * _cfg.world_size
		var cs := CollisionShape3D.new()
		cs.shape = box
		cs.position = dir * (half + size.y * 0.5 - _cfg.cell_size)
		guard.add_child(cs)
	parent.add_child(guard)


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


## How far the raised map edge stands out of (1) or lies back in (0) the rock round it, for its shading.
static func _crest(cfg: EnvironmentConfig, grid: PackedFloat32Array, n: int, i: int, j: int) -> float:
	var margin := int(cfg.rim_margin / cfg.cell_size)
	if i > margin and j > margin and i < n - 1 - margin and j < n - 1 - margin:
		return 0.0
	var at := grid[j * n + i]
	var rel := 0.0
	for r: int in CREST_REACH:
		# Along the wall only: across it the slope itself would count.
		var side := Vector2i(0, r) if mini(i, n - 1 - i) < mini(j, n - 1 - j) else Vector2i(r, 0)
		var a := grid[clampi(j - side.y, 0, n - 1) * n + clampi(i - side.x, 0, n - 1)]
		var b := grid[clampi(j + side.y, 0, n - 1) * n + clampi(i + side.x, 0, n - 1)]
		rel += (at - (a + b) * 0.5) / (r * cfg.cell_size)
	return clampf(0.55 + rel / CREST_REACH.size() * CREST_GAIN, 0.0, 1.0)


static func _slope(grid: PackedFloat32Array, n: int, i: int, j: int, cell: float) -> float:
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 1, n - 1)
	var j0 := maxi(j - 1, 0)
	var j1 := mini(j + 1, n - 1)
	return Vector2((grid[j * n + i1] - grid[j * n + i0]) / (i1 - i0), (grid[j1 * n + i] - grid[j0 * n + i]) / (j1 - j0)).length() / cell


## Worlds from before terrain version 5 keep their ground, a wall of needles at the edge. Only its look is
## changed, high up and only where it is too steep to stand: the needles swell into shoulders that run together.
func _soften_old_edge() -> PackedFloat32Array:
	var n := grid_size(_cfg)
	var out := heights.duplicate()
	var margin := int(_cfg.rim_margin / _cfg.cell_size)
	var noise := FastNoiseLite.new()
	noise.frequency = OLD_EDGE_FREQUENCY
	for j in n:
		for i in n:
			var in_x := mini(i, n - 1 - i)
			var in_z := mini(j, n - 1 - j)
			var beyond := (margin - mini(in_x, in_z)) * _cfg.cell_size
			if beyond <= OLD_EDGE_RISE.x:
				continue
			# Never over ground someone could stand on: it would bury them.
			var steep := smoothstep(OLD_EDGE_STEEP.x, OLD_EDGE_STEEP.y, _slope(heights, n, i, j, _cfg.cell_size))
			if steep <= 0.0:
				continue
			var side := n if in_x < in_z else 1
			var along := j if in_x < in_z else i
			var at := heights[j * n + i]
			var top := at
			for k in range(maxi(-OLD_EDGE_SPAN, -along), mini(OLD_EDGE_SPAN, n - 1 - along) + 1):
				top = maxf(top, heights[j * n + i + k * side] - absf(k) * _cfg.cell_size * OLD_EDGE_SLOPE)
			var share := smoothstep(OLD_EDGE_RISE.x, OLD_EDGE_RISE.y, beyond) * (0.72 + 0.5 * noise.get_noise_2d(i, j)) * steep
			out[j * n + i] = lerpf(at, top, clampf(share, 0.0, 1.0))
	return out


## Surface arrays of one chunk (grid cells i0..i0+cells, j0..j0+cells, every `step` cells) plus skirts.
## Vertex colour: R = gully 0 .. crest 1 on the raised map edge (0 inside it), G/B/A = grove/badlands/barrens soft blend weights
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
			colors.append(Color(_crest(cfg, grid, n, gi, gj), bw.y, bw.z, bw.w))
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
