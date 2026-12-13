class_name SalvageModel
extends RefCounted
## Bake the damaged assemblies once. UV2.x selects a finish in the shared shader.
const DARK := Color("283641")
const STEEL := Color("738899")
const BONE := Color("e8e2ce")
const RUST := Color("ec742b")
const LIGHT := Color("4df2ef")
const BLUE := Color("19768b")
const ACROSS := Basis(Vector3.BACK, PI / 2.0)
const FRONT := Basis(Vector3.RIGHT, PI / 2.0)
static var _models: Dictionary = {}
static var _finish: ShaderMaterial
var _st := SurfaceTool.new()
var _frame := Transform3D.IDENTITY


func attach(body: Node3D, id: String) -> float:
	if not _models.has(id):
		if _finish == null:
			_finish = ShaderMaterial.new()
			_finish.shader = preload("res://game/unlocks/salvage.gdshader")
			_finish.set_shader_parameter("wear", PropModel._noise_texture())
		_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		match id:
			"crashed_fabricator": _fabricator()
			"tank_fragment": _tank()
			"solar_array_wreck": _solar()
			"extractor_fragment": _extractor()
		_st.index()
		_st.set_material(_finish)
		_models[id] = _st.commit()
	var node := MeshInstance3D.new()
	node.name = "Salvage"
	node.mesh = _models[id]
	body.add_child(node)
	return {"crashed_fabricator": 1.5, "tank_fragment": 1.1}.get(id, 1.6)


func _part(m: PrimitiveMesh, at: Vector3, tint: Color, kind: int, turn: Basis) -> void:
	var a := m.get_mesh_arrays()
	var xf := _frame * Transform3D(turn, at)
	for i: int in a[Mesh.ARRAY_INDEX]:
		_st.set_color(tint)
		_st.set_normal(xf.basis * a[Mesh.ARRAY_NORMAL][i])
		# BoxMesh uses a packed atlas. Remap each face for continuous edge wear.
		var uv: Vector2 = a[Mesh.ARRAY_TEX_UV][i]
		if m is BoxMesh:
			var pt: Vector3 = a[Mesh.ARRAY_VERTEX][i] / m.size
			var n: Vector3 = a[Mesh.ARRAY_NORMAL][i]
			uv = Vector2(pt.z if absf(n.x) > .5 else pt.x, pt.z if absf(n.y) > .5 else -pt.y) + Vector2.ONE * .5
		_st.set_uv(uv)
		_st.set_uv2(Vector2(kind, 0))
		_st.add_vertex(xf * a[Mesh.ARRAY_VERTEX][i])


func _box(at: Vector3, size: Vector3, col: Color, kind := 0, turn := Basis.IDENTITY) -> void:
	var m := BoxMesh.new()
	m.size = size
	_part(m, at, col, kind, turn)


func _drum(at: Vector3, r: float, h: float, col: Color, turn := Basis.IDENTITY, taper := 1.0) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = r
	m.top_radius = r * taper
	m.height = h
	m.radial_segments = 16 if r > .1 else 8
	m.rings = 0
	_part(m, at, col, 0, turn)


func _hose(points: Array[Vector3], r: float, col: Color) -> void:
	for i in range(1, points.size()):
		var delta := points[i] - points[i-1]
		_drum(points[i-1] + delta * .5, r, delta.length() + r * .5, col, Basis(Quaternion(Vector3.UP, delta.normalized())))


func _reader(at: Vector3) -> void:
	_box(at, Vector3(.37,.115,.06), DARK)
	_box(at + Vector3.BACK*.032, Vector3(.29,.045,.012), LIGHT, 3)


func _fabricator() -> void:
	_frame = Transform3D(Basis(Vector3.BACK,-.085), Vector3(0,.73,0))
	_box(Vector3(0,0,-.19), Vector3(1.68,1.36,.76), DARK)
	for side in [-1,1]:
		_box(Vector3(0,side*.55,0), Vector3(1.74,.29,1.18), STEEL)
		_box(Vector3(side*.754,0,0), Vector3(.24,1.45,1.22), BONE)
		_box(Vector3(side*.878,.27,0), Vector3(.02,.32,1.2), RUST)
		_box(Vector3(side*.75,.28,.618), Vector3(.24,.31,.025), RUST)
		_drum(Vector3(side*.55,0,.36),.046,.86,STEEL)
		for j in 6:
			_box(Vector3(side*.89,-.36+j*.062,0),Vector3(.036,.033,.65),DARK)
		for y in [-.61,.61]:
			_drum(Vector3(side*.75,y,.615),.041,.04,DARK,FRONT)
	for i in 8:
		_drum(Vector3(-.405+i*.11,0,.209),.024,.82,RUST if i%3 else STEEL)
	_drum(Vector3(0,.22,.4),.044,1.21,STEEL,ACROSS)
	_box(Vector3(-.18,.22,.4),Vector3(.34,.29,.28),BONE)
	_drum(Vector3(-.18,.002,.4),.041,.16,RUST,Basis.IDENTITY,2.8)
	_box(Vector3(0,-.38,.48),Vector3(1.27,.059,.57),DARK)
	_box(Vector3(0,-.48,.6),Vector3(1.26,.094,.025),RUST,1)
	_box(Vector3(-.4,.56,.6),Vector3(.3,.135,.02),BONE,4)
	_reader(Vector3(.32,.56,.6))
	_box(Vector3(.375,.05,.625),Vector3(.4,.61,.046),BLUE,0,Basis.from_euler(Vector3(.38,.3,-.24)))
	_hose([Vector3(.14,.41,.49),Vector3(.05,-.04,.65),Vector3(.13,-.22,.68),Vector3(.34,-.26,.66),Vector3(.43,-.13,.58)],.023,RUST)
	for i in 5:
		_box(Vector3(-.35,.8*.4-i*.13,-.58),Vector3(.46,.054,.05),STEEL)
	_box(Vector3(.33,0,-.59),Vector3(.51,.63,.06),BONE,0,Basis(Vector3.BACK,.16))


func _tank() -> void:
	_frame = Transform3D(Basis(Vector3.BACK,.19), Vector3(-.14,.51,0))
	_drum(Vector3.ZERO,.437,1.38,BONE,ACROSS)
	for side in [-1,1]:
		_drum(Vector3(side*.56,0,0),.46,.19,BLUE,ACROSS)
		_drum(Vector3(side*.68,0,0),.477,.08,DARK,ACROSS)
		_drum(Vector3(side*.34,0,0),.453,.046,STEEL,ACROSS)
	_drum(Vector3(.81,0,0),.42,.2,STEEL,ACROSS.inverse(),.45)
	_drum(Vector3(.96,0,0),.145,.17,DARK,ACROSS)
	_hose([Vector3(.98,0,0),Vector3(1.08,.09,0),Vector3(1.03,.35,.08)],.069,RUST)
	_box(Vector3(0,.04,.43),Vector3(.46,.31,.085),BLUE)
	_reader(Vector3(0,.1,.48))
	_box(Vector3(0,-.039,.48),Vector3(.27,.082,.02),BONE,4)
	_drum(Vector3(.73,.22,.33),.14,.17,DARK,FRONT)
	_drum(Vector3(.73,.22,.42),.113,.018,BONE,FRONT)
	_box(Vector3(.71,.24,.44),Vector3(.018,.142,.014),RUST,0,Basis(Vector3.BACK,.73))


func _solar() -> void:
	_box(Vector3(0,.13,0),Vector3(1.33,.25,.57),STEEL)
	_reader(Vector3(0,.17,.29))
	for side in [-1,1]:
		_frame = Transform3D.IDENTITY
		_hose([Vector3(.36*side,.21,0),Vector3(.5*side,.87-.12*side,-.12)],.072,DARK)
		_frame = Transform3D(Basis.from_euler(Vector3(.58,.16*side,-.25 if side>0 else .067)), Vector3(.529*side,.97-.145*side,0))
		_box(Vector3.ZERO,Vector3(.96,1.28,.105),DARK)
		_box(Vector3(0,0,.056),Vector3(.91,1.22,.014),BLUE,2)
		for edge in [-1,1]:
			_box(Vector3(edge*.482,0,0),Vector3(.043,1.32,.16),BONE)
			_box(Vector3(0,edge*.645,0),Vector3(.99,.05,.158),STEEL)
			_box(Vector3(0,edge*.46,-.068),Vector3(.94,.063,.06),STEEL)
		_box(Vector3(0,0,-.09),Vector3(.35,.265,.12),RUST)
		_box(Vector3(0,0,-.155),Vector3(.22,.08,.02),BONE,4)
	_hose([Vector3(-.42,-.58,.09),Vector3(-.32,-.29,.16),Vector3(-.12,-.27,.14),Vector3(0,-.55,.12),Vector3(-.015,-.72,.02)],.017,RUST)
	_box(Vector3(.39,-.6,.107),Vector3(.27,.08,.06),BONE,0,Basis(Vector3.BACK,.45))


func _extractor() -> void:
	_box(Vector3(0,.295,0),Vector3(1.21,.49,1.05),DARK)
	for s in [-1,1]:
		_box(Vector3(s*.541,.32,0),Vector3(.19,.58,1.15),RUST)
		_box(Vector3(s*.54,.09,0),Vector3(.32,.17,1.31),STEEL)
		for i in 7:
			_box(Vector3(s*.642,.375,i*.123-.368),Vector3(.025,.247,.052),DARK)
		_drum(Vector3(s*.51,.653,-.22),.086,.47,STEEL)
		_drum(Vector3(s*.51,.845,-.22),.104,.13,DARK)
	_reader(Vector3(0,.32,.535))
	_box(Vector3(0,.47,.538),Vector3(.875,.083,.033),RUST,1)
	_frame = Transform3D(Basis(Vector3.BACK,.31),Vector3(0,.54,0))
	_drum(Vector3.ZERO,.45,.25,STEEL)
	_drum(Vector3(0,.139,0),.354,.12,DARK)
	_drum(Vector3(0,.606,0),.226,.92,STEEL,Basis.IDENTITY,.28)
	for i in 32:
		var angle := i*.52
		var r := .28-.006*i
		var offset := Vector3(sin(angle)*r,.202+.025*i,cos(angle)*r)
		_box(offset,Vector3(.58*r,.059,r*.68),RUST,0,Basis(Vector3.UP,angle)*Basis(Vector3.BACK,.21))
