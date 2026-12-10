class_name ProcMesh
extends RefCounted
## CPU-side procedural geometry (positions, normals, vertex colors, UVs, triangle indices).
## Kept as plain arrays so collision shapes can be built from it on headless servers, where
## the dummy rendering server does not retain mesh data. `to_mesh()` is for clients only.
##
## Conventions: Godot front faces are clockwise. Vertex color RGB = albedo, color.a = glow mask
## (read by flora.gdshader). UV.x = height weight 0..1 used for wind sway.

var verts: PackedVector3Array = PackedVector3Array()
var normals: PackedVector3Array = PackedVector3Array()
var colors: PackedColorArray = PackedColorArray()
var uvs: PackedVector2Array = PackedVector2Array()
var indices: PackedInt32Array = PackedInt32Array()


func is_empty() -> bool:
	return verts.is_empty()


## Adds one triangle (clockwise front) with a flat normal.
func add_triangle(a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, ua: float = 0.0, ub: float = 0.0, uc: float = 0.0) -> void:
	var n := (c - a).cross(b - a).normalized()
	var base := verts.size()
	verts.append_array(PackedVector3Array([a, b, c]))
	normals.append_array(PackedVector3Array([n, n, n]))
	colors.append_array(PackedColorArray([ca, cb, cc]))
	uvs.append_array(PackedVector2Array([Vector2(ua, 0.0), Vector2(ub, 0.0), Vector2(uc, 0.0)]))
	indices.append_array(PackedInt32Array([base, base + 1, base + 2]))


## Appends `other` transformed by `xform`.
func append(other: ProcMesh, xform: Transform3D) -> void:
	var base := verts.size()
	for i in other.verts.size():
		verts.append(xform * other.verts[i])
		normals.append((xform.basis * other.normals[i]).normalized())
	colors.append_array(other.colors)
	uvs.append_array(other.uvs)
	for idx: int in other.indices:
		indices.append(base + idx)


## Triangle soup (3 vertices per triangle) for ConcavePolygonShape3D.
func faces() -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(indices.size())
	for i in indices.size():
		out[i] = verts[indices[i]]
	return out


func points() -> PackedVector3Array:
	return verts


func get_aabb() -> AABB:
	if verts.is_empty():
		return AABB()
	var lo := verts[0]
	var hi := verts[0]
	for v: Vector3 in verts:
		lo = lo.min(v)
		hi = hi.max(v)
	return AABB(lo, hi - lo)


func to_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Recomputes normals; smooth = averaged across shared vertices, else flat (de-indexes).
func shade(smooth: bool) -> void:
	if not smooth:
		_deindex()
		return
	var acc := PackedVector3Array()
	acc.resize(verts.size())
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var n := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		acc[a] += n
		acc[b] += n
		acc[c] += n
	for i in acc.size():
		acc[i] = acc[i].normalized() if acc[i].length_squared() > 0.0 else Vector3.UP
	normals = acc


func _deindex() -> void:
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var nc := PackedColorArray()
	var nu := PackedVector2Array()
	var ni := PackedInt32Array()
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var n := (verts[c] - verts[a]).cross(verts[b] - verts[a]).normalized()
		for k: int in [a, b, c]:
			ni.append(nv.size())
			nv.append(verts[k])
			nn.append(n)
			nc.append(colors[k])
			nu.append(uvs[k])
	verts = nv
	normals = nn
	colors = nc
	uvs = nu
	indices = ni


## Grid of positions [ring][column] -> quads. `wrap` joins last column to the first.
static func from_grid(grid: Array[PackedVector3Array], ring_colors: PackedColorArray, ring_uv_x: PackedFloat32Array, wrap: bool, smooth: bool) -> ProcMesh:
	var pm := ProcMesh.new()
	var rings := grid.size()
	var cols := grid[0].size()
	for i in rings:
		for j in cols:
			pm.verts.append(grid[i][j])
			pm.colors.append(ring_colors[i])
			pm.uvs.append(Vector2(ring_uv_x[i], float(j) / float(maxi(1, cols))))
	pm.normals.resize(pm.verts.size())
	var col_count := cols if wrap else cols - 1
	for i in rings - 1:
		for j in col_count:
			var j2 := (j + 1) % cols
			var a := i * cols + j
			var b := i * cols + j2
			var c := (i + 1) * cols + j
			var d := (i + 1) * cols + j2
			pm.indices.append_array(PackedInt32Array([a, b, c, b, d, c]))
	pm.shade(smooth)
	return pm
