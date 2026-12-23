class_name StationGeometry
extends Machine
## Shared mesh batching for two-part base instruments. Colours and surfaces come from Livery; the meshes are
## drawn with the same prop material as the Blender machines, so MINT and LENS marks light up with the power.
const STEEL := Livery.STEEL
const FRAME := Livery.DARK_METAL
const PORCELAIN := Livery.CERAMIC
const SIGNAL := Livery.ORANGE
const MINT := Livery.SCREEN
const LENS := Color("65cffa")
## Dark display glass and the unlit cells on it.
const GLASS := Livery.RECESS
const DIM := Color(0.10, 0.22, 0.235)

var _batch: SurfaceTool


func _begin() -> void:
	_batch = SurfaceTool.new()
	_batch.begin(Mesh.PRIMITIVE_TRIANGLES)


func _end() -> ArrayMesh:
	_batch.set_material(PropModel.material(MACHINE_SCORCH))
	_batch.index()
	var result := _batch.commit()
	_batch = null
	return result


## Sets the vertex colour, glow mask and surface values prop.gdshader reads for one tint of the palette.
static func paint(st: SurfaceTool, tint: Color) -> void:
	var lit := tint == MINT or tint == LENS
	st.set_color(Color(tint, Livery.SCREEN_GLOW if lit else 0.0))
	st.set_uv(Livery.GLASS if tint == GLASS or tint == DIM else (Livery.METAL if tint == FRAME or tint == STEEL else Livery.PAINT))
	st.set_uv2(Vector2(Livery.WEATHER, 0.0))


func _part(mesh: PrimitiveMesh, pos: Vector3, color: Color, turn: Basis = Basis.IDENTITY) -> void:
	var a := mesh.get_mesh_arrays()
	for i: int in a[Mesh.ARRAY_INDEX]:
		paint(_batch, color)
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


