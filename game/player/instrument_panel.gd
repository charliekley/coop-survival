class_name InstrumentPanel
extends RefCounted
## Small hard-surface details in the local coordinates of the GLBs. Bake all fixed
## markings for each instrument into one opaque vertex-coloured surface.
const HOUSING := Color("192538")
const INSET := Color("091221")
const EDGE := Color("8295a9")
const AMBER := Color("ffac39")
const SIGNAL := Color("64ffe8")
const SCALE_WIDTH := 0.060
var _batch := SurfaceTool.new()


func _init() -> void:
	_batch.begin(Mesh.PRIMITIVE_TRIANGLES)


func _plate(center: Vector3, width: float, height: float, paint: Color, angle := 0.0, yaw := 0.0) -> void:
	var plane := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, angle)
	var x := plane.x * (0.5 * width)
	var y := plane.y * (0.5 * height)
	_batch.set_color(paint)
	_batch.set_normal(plane.z)
	for offset: Vector3 in [-x+y, x+y, x-y, x-y, -x-y, -x+y]:
		_batch.add_vertex(center + offset)


func _attach(root: Node3D) -> void:
	var panel := MeshInstance3D.new()
	panel.name = "InstrumentPanel"
	panel.mesh = _batch.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	panel.material_override = mat
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(panel)


## The workbench lost its right-hand display. A fractured LCD and hazard strip
## identify the basic station even with the hints disabled.
func damaged_display(root: Node3D) -> void:
	_plate(Vector3(0.32, 1.55, -0.168), 0.511, 0.33, INSET)
	for i in 4:
		_plate(Vector3(0.32, 1.668 - i * 0.018, -0.165), 0.47, 0.01, HOUSING)
	for side: int in [-1, 1]:
		_plate(Vector3(0.32 + side * 0.058, 1.55, -0.162), 0.023, 0.21, AMBER, side * 0.56)
	_plate(Vector3(0.32, 1.46, -0.161), 0.24, 0.022, AMBER)
	_plate(Vector3(0.32, 1.556, -0.160), 0.019, 0.067, AMBER)
	_plate(Vector3(0.32, 1.496, -0.160), 0.019, 0.019, AMBER)
	for delta: Vector2 in [Vector2(0.096, 0.085), Vector2(-0.15, 0.065), Vector2(-0.062, -0.13), Vector2(0.073, -0.064)]:
		var p := Vector2(0.47, 1.53) + delta * 0.5
		_plate(Vector3(p.x, p.y, -0.158), delta.length(), 0.004, EDGE, delta.angle())
	_plate(Vector3(0.0, 1.947, -0.145), 1.35, 0.056, INSET)
	for i in 24:
		if i != 16 and i != 17:
			_plate(Vector3(-0.632 + 0.055 * i, 1.95, -0.142), 0.027, 0.041, AMBER, -0.46)
	_attach(root)


func scanner(root: Node3D) -> MeshInstance3D:
	_plate(Vector3(0, 0.033, 0.0604), 0.081, 0.040, EDGE)
	_plate(Vector3(0, 0.033, 0.0608), 0.079, 0.038, HOUSING)
	_plate(Vector3(0, 0.035, 0.0612), 0.066, 0.015, INSET)
	for i in 10:
		_plate(Vector3(-0.027 + 0.006 * i, 0.035, 0.0616), 0.0045, 0.009, SIGNAL if i < 2 else Color("235264"))
	for i in 4:
		_plate(Vector3(0.014 + i * 0.005, 0.021, 0.0614), 0.003, 0.006, AMBER, -0.44)
	for i in 3:
		_plate(Vector3(-0.029 + i * 0.009, 0.021, 0.0614), 0.007, 0.002, EDGE)
	for side: int in [-1, 1]:
		for i in 5:
			_plate(Vector3(side * 0.0505, 0.052, -0.068 + 0.015 * i), 0.009, 0.015, INSET, -0.3 * side, side * PI * 0.5)
		for i in 2:
			_plate(Vector3(side * 0.0505, 0.034, -0.116 + 0.012 * i), 0.007, 0.041, AMBER, 0.25 * side, side * PI * 0.5)
	_attach(root)
	var fill := MeshInstance3D.new()
	fill.name = "ScanLevel"
	var quad := QuadMesh.new()
	quad.size = Vector2(SCALE_WIDTH, 0.009)
	fill.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = SIGNAL
	fill.material_override = mat
	fill.position = Vector3(0.0, 0.035, 0.062)
	fill.visible = false
	root.add_child(fill)
	return fill
