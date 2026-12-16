class_name StationGeometry
extends Machine
## Shared mesh batching for two-part base instruments.
const STEEL := Color("456075")
const FRAME := Color("172f40")
const PORCELAIN := Color("cfddd9")
const SIGNAL := Color("ff7429")
const MINT := Color("38f4c6")
const LENS := Color("65cffa")

var _batch: SurfaceTool


func _begin() -> void:
	_batch = SurfaceTool.new()
	_batch.begin(Mesh.PRIMITIVE_TRIANGLES)


func _end() -> ArrayMesh:
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.roughness = 0.52
	finish.metallic = 0.22
	_batch.set_material(finish)
	_batch.index()
	var result := _batch.commit()
	_batch = null
	return result


func _part(mesh: PrimitiveMesh, pos: Vector3, color: Color, turn: Basis = Basis.IDENTITY) -> void:
	var a := mesh.get_mesh_arrays()
	for i: int in a[Mesh.ARRAY_INDEX]:
		_batch.set_color(color)
		_batch.set_normal(turn * Vector3(a[Mesh.ARRAY_NORMAL][i]))
		_batch.add_vertex(pos + turn * Vector3(a[Mesh.ARRAY_VERTEX][i]))


func _drum(y: float, radius: float, height: float, tint: Color, taper := 1.0) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = radius
	m.top_radius = radius * taper
	m.height = height
	m.radial_segments = 16
	m.rings = 1
	_part(m, Vector3.UP * y, tint)


func _bar(pos: Vector3, size: Vector3, tint: Color, yaw := 0.0) -> void:
	var m := BoxMesh.new()
	m.size = size
	var b := Basis(Vector3.UP, yaw)
	_part(m, b * pos, tint, b)


