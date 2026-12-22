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
const HEIGHTS := {
	"crashed_fabricator":1.5, "tank_fragment":1.1, "solar_array_wreck":1.6, "extractor_fragment":1.6,
	"aft_condenser":1.9, "aft_thruster":1.0, "survey_drill":2.4, "alien_artifact":4.8,
	"chem_lab_fragment":1.4, "arc_furnace_fragment":1.6, "geothermal_probe":1.3, "assembler_fragment":1.2,
	"tool_locker":1.7,
}
const BRASS := Color("dca658")
const RUBBER := Color("15232b")
const CERAMIC := Color("b6ced0")
const EMBER := Color("ff6831")
static var _models: Dictionary = {}
static var _finish: ShaderMaterial
var _factory_finish := false
var _tint := RUST
var _st := SurfaceTool.new()
var _frame := Transform3D.IDENTITY


## Like attach(), for models drawn in several colours: `id` must name the colour as well (one mesh each).
func attach_tinted(body: Node3D, id: String, tint: Color) -> float:
	_tint = tint
	return attach(body, id)


func attach(body: Node3D, id: String) -> float:
	if not _models.has(id):
		if _finish == null:
			_finish = ShaderMaterial.new()
			_finish.shader = load("res://game/unlocks/salvage.gdshader")
			_finish.set_shader_parameter("wear", PropModel._noise_texture())
		_frame = Transform3D.IDENTITY
		_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_factory_finish = id in ["sensor_leaf", "seal_leaf", "cot", "field_desk", "pot", "supply_shelf", "sunset_print", "specimen_case"]
		match id:
			"crashed_fabricator": _fabricator()
			"tank_fragment": _tank()
			"solar_array_wreck": _solar()
			"extractor_fragment": _extractor()
			"aft_condenser": _condenser()
			"aft_thruster": _thruster()
			"survey_drill": _drill()
			"chem_lab_fragment": _grove_lab()
			"arc_furnace_fragment": _kiln()
			"geothermal_probe": _probe()
			"assembler_fragment": _gantry()
			"tool_locker": _locker()
			"alien_artifact": _artifact()
			"cabin": _cabin()
			"sensor_leaf", "seal_leaf": _leaf(id == "seal_leaf")
			"cot": _bed()
			"supply_shelf": _shelf()
			"field_desk": _desk()
			"pot": _planter()
			"specimen_case": _case()
			"sunset_print": _poster()
			"hull_liner": _liner()
			"kiln_front": _kiln_front()
			"kiln_gate": _kiln_gate()
			"feed_screw": _feed_screw()
			"arc_gate": _arc_gate()
			"extractor_skirt": _extractor_skirt()
			_:
				if id.begins_with(CacheVisual.LID):
					_supply_lid()
				elif id.begins_with(CacheVisual.CASE_PREFIX):
					_supply_case()
				else:
					_box(Vector3.UP*.5,Vector3.ONE,STEEL)
		_st.index()
		_st.set_material(_finish)
		_models[id] = _st.commit()
	var node := MeshInstance3D.new()
	node.name = "Salvage"
	node.mesh = _models[id]
	body.add_child(node)
	return HEIGHTS.get(id,1.0)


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
		_st.set_uv2(Vector2(kind, 1 if _factory_finish else 0))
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


static func clear_cache() -> void:
	_models.clear()
	_finish = null


## Rectangular tube between two casing joints.
func _strut(a: Vector3,b: Vector3,width: float,col: Color,depth := 0.0) -> void:
	var delta := b-a
	_box((a+b)*.5,Vector3(width,delta.length(),depth if depth>0 else width),col,0,Basis(Quaternion(Vector3.UP,delta.normalized())))


func _skid(width: float,depth: float) -> void:
	for side: float in [-1.,1.]:
		_box(Vector3(side*width*.39,.07,0),Vector3(.17,.14,depth),RUBBER)
		_box(Vector3(0,.17,side*depth*.39),Vector3(width,.13,.16),STEEL)
		_drum(Vector3(side*width*.39,.24,depth*.39),.047,.03,BRASS)
	_box(Vector3(0,.215,0),Vector3(width*.89,.075,depth*.79),DARK)


func _condenser() -> void:
	_skid(1.58,1.22)
	_frame = Transform3D(Basis(Vector3.BACK,.105),Vector3(-.21,.25,0))
	_drum(Vector3.UP*.73,.406,1.27,CERAMIC)
	_drum(Vector3.UP*1.47,.404,.21,STEEL,Basis.IDENTITY,.41)
	for y: float in [.14,.38,1.09,1.36]:
		_drum(Vector3.UP*y,.441,.075,BLUE if y < .5 else DARK)
	_drum(Vector3.UP*1.6,.139,.11,BRASS)
	_box(Vector3(0,.73,.405),Vector3(.155,.62,.058),DARK)
	for i in 8:
		_box(Vector3(0,.49+.067*i,.44),Vector3(.107,.033,.016),LIGHT if i<4 else STEEL,3 if i<4 else 0)
	_frame = Transform3D.IDENTITY
	_box(Vector3(.485,.84,0),Vector3(.57,1.18,.59),BLUE)
	for i in 10:
		_box(Vector3(.49,.48+.09*i,.07),Vector3(.62,.04,.73),STEEL,0,Basis(Vector3.BACK,.075 if i>6 else 0.))
	_box(Vector3(.49,1.43,0),Vector3(.61,.16,.74),BONE)
	_hose([Vector3(-.15,1.79,0),Vector3(.03,1.87,-.04),Vector3(.45,1.72,-.02),Vector3(.46,1.5,0)],.048,BRASS)
	_hose([Vector3(.71,1.26,.38),Vector3(.84,.73,.54),Vector3(.61,.31,.69),Vector3(.1,.15,.67)],.034,RUBBER)
	_reader(Vector3(.48,.76,.461))


func _thruster() -> void:
	_skid(1.71,1.24)
	_frame = Transform3D(Basis(Vector3.BACK,-.09),Vector3(0,.55,-.23))
	_box(Vector3.ZERO,Vector3(1.59,.65,.6),DARK)
	for i in 3:
		var center := Vector3((i-1)*.558,0,.22)
		var tilt := Basis(Vector3.UP,.26 if i == 2 else 0.)
		_drum(center,.245,.4,STEEL,tilt*FRONT)
		for j in 4:
			_drum(center+tilt.z*(j*.06),.26-j*.017,.037,BRASS if j==1 else RUBBER,tilt*FRONT)
		var rim := center+tilt.z*.58
		_drum(center+tilt.z*.395,.15,.37,STEEL,tilt*FRONT,1.79)
		_drum(rim,.24,.022,RUBBER,tilt*FRONT)
		_drum(rim+tilt.z*.018,.127,.021,Color("7b3429"),tilt*FRONT)
		_drum(rim+tilt.z*.032,.095,.02,RUBBER,tilt*FRONT)
		for j in 14:
			if i==2 and j<4:
				continue
			var turn := tilt*Basis(Vector3.BACK,TAU*j/14.)
			_box(rim+turn.y*.247-turn.z*.05,Vector3(.093,.052,.183),STEEL if j%2 else DARK,0,turn*Basis(Vector3.RIGHT,-.27))
			_box(rim+turn.y*.106+turn.z*.021,Vector3(.032,.024,.02),EMBER,5,turn)
	_box(Vector3(.07,.39,-.06),Vector3(1.4,.105,.55),BONE)
	_box(Vector3(.32,.44,.06),Vector3(.58,.023,.18),RUST,1)
	_reader(Vector3(-.31,.39,.232))


func _drill() -> void:
	for i in 3:
		var a := Basis(Vector3.UP,i*TAU/3.+PI)
		var foot := a.z*.845 + Vector3.UP*.07
		var top := a.z*.27 + Vector3.UP*1.86
		_box(foot,Vector3(.37,.136,.28),DARK,0,a)
		_strut(foot,foot.lerp(top,.49),.088,STEEL)
		_strut(foot.lerp(top,.42),top,.15,BRASS)
		_strut(foot.lerp(top,.41),foot.lerp(top,.52),.19,RUBBER)
		_strut(foot.lerp(top,.57),a.z*.12+Vector3.UP*1.45,.047,STEEL)
	_drum(Vector3.UP*1.01,.091,1.9,STEEL)
	for i in 54:
		var turn := Basis(Vector3.UP,i*.435)
		_box(Vector3.UP*(.092+.022*i)+turn.z*.12,Vector3(.106,.045,.148),BRASS if i%9 else STEEL,0,turn*Basis(Vector3.BACK,.34))
	_drum(Vector3.UP*1.54,.18,.39,DARK)
	_drum(Vector3.UP*1.89,.426,.29,BRASS)
	_drum(Vector3.UP*2.169,.32,.296,STEEL)
	for i in 4:
		_drum(Vector3.UP*(2.05+i*.079),.36,.034,RUBBER)
	_drum(Vector3.UP*2.34,.29,.12,RUST)
	_reader(Vector3(0,1.91,.43))
	_hose([Vector3(.31,2.17,0),Vector3(.54,1.75,.12),Vector3(.61,.99,.24),Vector3(.47,.63,.41)],.034,DARK)


func _grove_lab() -> void:
	_skid(1.6,1.06)
	_box(Vector3(0,.76,-.23),Vector3(1.53,1.06,.41),BLUE)
	_box(Vector3(0,.39,.16),Vector3(1.52,.29,.64),CERAMIC)
	for i in 4:
		var x := -.54+i*.256
		_drum(Vector3(x,.79,.211),.097,.52,Color("327e83") if i%2 else Color("7cb765"))
		for h: float in [.57,1.03]:
			_drum(Vector3(x,h,.211),.11,.071,BRASS if i==2 else STEEL)
		_box(Vector3(x,.79,.307),Vector3(.024,.31,.014),LIGHT,3)
	_box(Vector3(-.21,1.113,.128),Vector3(1.164,.115,.67),BONE,0,Basis(Vector3.BACK,-.063))
	_box(Vector3(.55,.82,.12),Vector3(.4,.64,.68),DARK)
	_box(Vector3(.55,.875,.47),Vector3(.31,.24,.024),BLUE,2)
	_reader(Vector3(-.18,.39,.488))
	for i in 12:
		var x := .44+.27*sin(i*2.42)
		var y := 1.15 if i<6 else .27
		var pos := Vector3(x,y,.25+.23*cos(i*1.71))
		var h := .065+.016*(i%6)
		var axis := Basis(Vector3.BACK,.4*sin(i*2.))
		_drum(pos+axis.y*h*.5,.027,h,BONE,axis)
		var cap := CylinderMesh.new()
		cap.bottom_radius = h*.91
		cap.top_radius = h*.28
		cap.height = h*.54
		cap.rings = 0
		cap.radial_segments = 10
		_part(cap,pos+axis.y*h,Color("bd69c9") if i%3 else Color("89ddd0"),6,axis)


func _kiln() -> void:
	_skid(1.68,1.53)
	_drum(Vector3.UP*.73,.701,.96,DARK)
	_drum(Vector3.UP*1.29,.68,.26,STEEL,Basis.IDENTITY,.71)
	for i in 14:
		var rot := Basis(Vector3.UP,TAU*i/14.)
		if i in [0,1,13]:
			continue
		_box(rot.z*.701+Vector3.UP*.74,Vector3(.29,.83,.085),RUST if i%3 else BRASS,0,rot)
	for y: float in [.31,1.13]:
		_drum(Vector3.UP*y,.77,.083,STEEL)
	_box(Vector3(0,.725,.68),Vector3(.87,.674,.16),STEEL)
	_box(Vector3(0,.725,.765),Vector3(.756,.55,.032),RUBBER)
	for i in 7:
		_box(Vector3((i-3)*.097,.716,.8),Vector3(.041,.436,.035),EMBER,5)
	for side: float in [-1.,1.]:
		_box(Vector3(side*.38,.715,.84),Vector3(.206,.624,.087),DARK,0,Basis(Vector3.BACK,side*.09))
		_drum(Vector3(side*.347,1.469,-.042),.129,.25,DARK)
		_drum(Vector3(side*.347,1.596,-.042),.093,.016,BRASS)
	_reader(Vector3(0,1.145,.78))
	_hose([Vector3(.65,1.18,0),Vector3(.91,1.05,.28),Vector3(.915,.58,.39),Vector3(.75,.33,.45)],.049,BRASS)


func _probe() -> void:
	_drum(Vector3.UP*.51,.129,1.04,STEEL)
	for i in 3:
		var rot := Basis(Vector3.UP,PI+i*TAU/3.)
		var foot := rot.z*.764+Vector3.UP*.057
		_box(foot,Vector3(.3,.11,.31),DARK,0,rot)
		_strut(foot,Vector3.UP*.82+rot.z*.177,.084,BRASS,.115)
		_strut(foot.lerp(Vector3.UP*.82+rot.z*.177,.38),Vector3.UP*.34,.046,STEEL)
		_drum(foot+Vector3.UP*.065,.063,.087,RUST)
	for i in 6:
		_drum(Vector3.UP*(.19+i*.075),.22,.037,RUST if i%2 else RUBBER)
	_drum(Vector3.UP*.774,.279,.36,BONE)
	_drum(Vector3.UP*.969,.32,.086,BLUE)
	_reader(Vector3(0,.763,.291))
	_frame = Transform3D(Basis(Vector3.BACK,.32)*Basis(Vector3.RIGHT,.33),Vector3(0,1.029,0))
	_drum(Vector3.UP*.057,.165,.106,RUBBER)
	_drum(Vector3.UP*.168,.21,.163,STEEL,Basis.IDENTITY,1.9)
	_drum(Vector3.UP*.25,.365,.018,BLUE)
	_drum(Vector3.UP*.33,.029,.186,BRASS)
	_drum(Vector3.UP*.426,.062,.062,RUST)


func _gantry() -> void:
	_skid(1.71,1.32)
	_box(Vector3(0,.43,0),Vector3(1.54,.38,1.04),CERAMIC)
	_box(Vector3(0,.65,0),Vector3(1.63,.093,1.12),DARK)
	_box(Vector3(.29,.427,.528),Vector3(.78,.21,.025),DARK)
	for i in 8:
		_box(Vector3(-.015+i*.085,.424,.549),Vector3(.039,.142,.056),STEEL,0,Basis(Vector3.BACK,-.25))
	_reader(Vector3(-.424,.424,.545))
	_box(Vector3(0,.634,.564),Vector3(1.368,.064,.017),RUST,1)
	for i in 6:
		_drum(Vector3(-.16+i*.15,.73,.077),.056,.852,STEEL,FRONT)
	var a := Vector3(-.596,.782,-.135)
	var b := Vector3(.026,1.113,-.19)
	var c := Vector3(.545,.895,.25)
	_strut(a,b,.18,RUST,.24)
	_strut(b,c,.134,BRASS)
	for pt: Vector3 in [a,b,c]:
		_drum(pt,.123,.313,DARK,FRONT)
		_drum(pt+Vector3.BACK*.163,.081,.034,STEEL,FRONT)
		_drum(pt+Vector3.BACK*.185,.04,.022,BRASS,FRONT)
	_hose([a+Vector3.UP*.056,Vector3(-.43,1.12,-.18),b+Vector3.UP*.118,c],.034,RUBBER)
	for sign_x: float in [-1.,1.]:
		_strut(c+Vector3(sign_x*.118,0,0),c+Vector3(sign_x*.072,-.134,.182),.049,DARK)


func _artifact() -> void:
	# Three split basalt blades surround a luminous spindle.
	for i in 3:
		var turn := Basis(Vector3.UP,PI+i*TAU/3.)
		_frame = Transform3D(turn,Vector3.ZERO)
		var lean := Basis(Vector3.RIGHT,-.065)
		_box(Vector3(0,1.655,.53),Vector3(.53,3.31,.436),Color("233347"),8,lean)
		_box(Vector3(0,3.413,.316),Vector3(.40,.565,.37),Color("425169"),8,lean)
		_box(Vector3(0,1.642,.753),Vector3(.085,2.83,.029),Color("72eddc"),7,lean)
		for j in 10:
			var y := .52+j*.275
			var x := .127 if j%2 else -.127
			_box(Vector3(x,y,.753-(y-1.65)*.065),Vector3(.145 if j%3 else .075,.037,.032),Color("7ffde4"),7,lean*Basis(Vector3.BACK,.48 if x>0 else -.48))
		_box(Vector3(0,.225,.637),Vector3(.67,.446,.42),Color("536273"),8)
	_frame = Transform3D.IDENTITY
	_drum(Vector3.UP*1.91,.111,3.74,Color("367f86"))
	for i in 13:
		var rot := Basis(Vector3.UP,i*.209)
		_box(Vector3.UP*(.55+i*.239),Vector3(.30,.119,.30),Color("32edff"),7,rot)
	var shard := CylinderMesh.new()
	shard.radial_segments = 5
	shard.rings = 0
	shard.top_radius = .009
	shard.bottom_radius = .39
	shard.height = .835
	_part(shard,Vector3.UP*4.38,Color("355365"),8,Basis.IDENTITY)
	shard.height = .336
	_part(shard,Vector3.UP*3.773,Color("60efe3"),7,Basis(Vector3.RIGHT,PI))


## Bow faces local -Z. Keep every new piece along the upper wall, clear of the walkable breach.
func _liner() -> void:
	for i in 12:
		var turn := Basis(Vector3.BACK,1.925+i*.177)
		var normal := turn.x
		var edge := .29 + .24*sin(i*3.72)
		_frame = Transform3D(turn,normal*3.77+Vector3.BACK*edge)
		_box(Vector3.ZERO,Vector3(.28,.66,.41),STEEL)
		_box(Vector3(-.11,0,-.23),Vector3(.135,.6,.09),BRASS if i%3 else RUST)
		if i in [2,6,7,10]:
			for j in 4:
				_box(Vector3(-.043,j*.143-.21,.72),Vector3(.19,.12,1.29),Color("c59a57"),9,Basis(Vector3.UP,.093*sin(j)))
		else:
			_box(Vector3(.128,0,-.46),Vector3(.09,.626,1.11+.28*sin(i)),CERAMIC,0,Basis(Vector3.UP,.14*sin(i*2.2)))
		for z: float in [2.,5.4,8.8,12.2]:
			_box(Vector3(-.134,0,z),Vector3(.165,.675,.165),STEEL)
			if (i+int(z))%4 == 0:
				_box(Vector3(-.236,0,z),Vector3(.04,.31,.074),Color("ff873c"),3)
			if i%3 == 0:
				_box(Vector3(-.065,0,z-1.71),Vector3(.12,.164,3.35),BRASS)
				_box(Vector3(-.065,.238,z-1.71),Vector3(.12,.09,3.35),RUBBER)
		if i%3==1:
			_box(Vector3(-.048,0,1.083),Vector3(.08,.584,1.29),BONE,4)
	_frame = Transform3D.IDENTITY
	for i in 5:
		var origin := Basis(Vector3.BACK,2.34+i*.089).x*3.73
		var wire: Array[Vector3] = []
		for j in 14:
			var t := j/13.0
			var sag := sin(t*PI)*(.62+.23*i)
			wire.append(origin+Vector3(sag,-sag*.31,4.89*t+.24))
		_hose(wire,.033 if i%2 else .052,RUST if i==1 else RUBBER)
	for i in 3:
		var anchor := Basis(Vector3.BACK,2.96+i*.048).x*3.69
		var tail := anchor+Vector3(1.18+i*.37,-.38,-.31+i*.15)
		_hose([anchor+Vector3.BACK*.53,anchor+Vector3(.17,.04,-.24),tail],.041,RUST if i==0 else STEEL)
		_drum(tail,.073,.142,RUBBER,ACROSS)


func _kiln_front() -> void:
	for side: float in [-1.,1.]:
		_box(Vector3(side*.442,.551,.731),Vector3(.103,1.069,.119),DARK)
		_box(Vector3(side*.442,.551,.794),Vector3(.034,.992,.028),STEEL)
		_box(Vector3(side*.618,.53,.706),Vector3(.112,.58,.045),STEEL)
	_box(Vector3(0,.21,.746),Vector3(1.14,.15,.213),STEEL)
	_box(Vector3(0,.214,.86),Vector3(.913,.076,.019),RUST,1)
	_box(Vector3(0,.506,.757),Vector3(.579,.394,.04),EMBER,5)
	for j in 3:
		_drum(Vector3.UP*(1.153+j*.105),.73-j*.045,.046,DARK)
	_box(Vector3(0,1.046,.719),Vector3(.799,.11,.061),STEEL)


func _kiln_gate() -> void:
	_box(Vector3(0,.523,.822),Vector3(.833,.452,.084),DARK)
	for i in 4:
		_box(Vector3(0,.386+i*.09,.873),Vector3(.73,.058,.046),STEEL if i>0 else BRASS)
	_box(Vector3(0,.561,.904),Vector3(.27,.118,.028),DARK)
	_box(Vector3(0,.561,.922),Vector3(.204,.031,.017),RUST,3)


func _extractor_skirt() -> void:
	for i in 3:
		_drum(Vector3.UP*(.88+i*.217),.524-i*.023,.048,DARK)
	for i in 12:
		var rot := Basis(Vector3.UP,i*TAU/12.)
		_box(rot.z*.469+Vector3.UP,Vector3(.081,.124,.048),STEEL,0,rot)
	_drum(Vector3.UP*1.358,.31,.105,STEEL)
	_drum(Vector3.UP*1.604,.27,.064,BRASS)


func _feed_screw() -> void:
	_drum(Vector3.UP*.534,.126,.827,STEEL)
	for i in 39:
		var rot := Basis(Vector3.UP,i*.41)
		_box(rot.z*.164+Vector3.UP*(.17+i*.018),Vector3(.115,.048,.168),BRASS if i%5 else STEEL,0,rot*Basis(Vector3.BACK,.26))
	_drum(Vector3.UP*.812,.247,.163,RUBBER)


func _arc_gate() -> void:
	for i in 3:
		_box(Vector3(0,.474+i*.129,1.024),Vector3(.994,.105,.089),DARK)
		_box(Vector3(0,.483+i*.129,1.077),Vector3(.874,.032,.038),BRASS)
	for side: float in [-1.,1.]:
		_box(Vector3(side*.51,.6,1.024),Vector3(.083,.459,.11),STEEL)


## Interior detail in floor coordinates. Local +Z faces into the cabin.
func _cabin_wall(degrees: float) -> void:
	var out := Basis(Vector3.UP, deg_to_rad(degrees))
	_frame = Transform3D(out * Basis(Vector3.UP, PI), out.z * 2.42)


func _cabin() -> void:
	# A small keepsake pinned below the cracked instrument panel by the bunk.
	_cabin_wall(144.0)
	_frame = _frame * Transform3D(Basis(Vector3.BACK, -0.115), Vector3(-0.37, 1.07, 0.224))
	_box(Vector3.ZERO, Vector3(.428,.376,.018), BONE)
	_box(Vector3(0,.025,.012), Vector3(.38,.276,.009), BONE, 10)
	_box(Vector3(.035,.192,.023), Vector3(.153,.063,.01), BRASS, 0, Basis(Vector3.BACK,.23))
	_box(Vector3(-.126,-.151,.015), Vector3(.102,.008,.009), BLUE)
	_box(Vector3(.015,-.151,.015), Vector3(.14,.008,.009), BLUE)
	_cabin_wall(108.0)
	# Shelf with a vacuum flask, a chipped enamel cup and folded spare blankets.
	_box(Vector3(0,.86,.14), Vector3(1.18,.055,.31), STEEL)
	for x: float in [-.5,.5]:
		_box(Vector3(x,.77,.136), Vector3(.055,.18,.065), DARK, 0, Basis(Vector3.RIGHT,.86))
	_drum(Vector3(-.38,1.044,.15),.079,.31,BLUE)
	_drum(Vector3(-.38,1.215,.15),.071,.06,STEEL)
	_drum(Vector3(-.38,1.09,.15),.08,.049,BONE)
	_drum(Vector3(-.126,.964,.17),.073,.15,BONE)
	_drum(Vector3(-.126,1.04,.17),.064,.005,DARK)
	_hose([Vector3(-.065,.92,.17),Vector3(.001,.927,.17),Vector3(.001,1.01,.17),Vector3(-.065,1.017,.17)],.012,BONE)
	for j in 3:
		_box(Vector3(.322,.93+.084*j,.15), Vector3(.394,.08,.232), BLUE if j<2 else RUST,9,Basis(Vector3.UP,.065*j))
	# Two spare air bottles retained by the same webbing as the crash seats.
	_cabin_wall(288.0)
	_frame.origin += _frame.basis * Vector3(.125,0,.36)
	for height: float in [1.05,1.69]:
		_box(Vector3(-.235,height,.028),Vector3(.46,.055,.12),STEEL)
	_box(Vector3(-.36,1.07,.076),Vector3(.51,1.08,.13),RUBBER)
	for x: float in [-.48,-.24]:
		_drum(Vector3(x,1.08,.213),.103,.79,BRASS)
		_drum(Vector3(x,1.51,.213),.103,.082,BONE,Basis.IDENTITY,.52)
		_drum(Vector3(x,1.58,.213),.045,.073,STEEL)
		_box(Vector3(x,1.623,.213),Vector3(.14,.032,.041),RUST)
		_box(Vector3(x,1.13,.315),Vector3(.1,.134,.009),CERAMIC)
		_box(Vector3(x,1.16,.323),Vector3(.076,.023,.01),BLUE)
	for y: float in [.79,1.33]:
		_box(Vector3(-.36,y,.327),Vector3(.534,.074,.041),DARK)
		_box(Vector3(-.36,y,.356),Vector3(.096,.089,.021),STEEL)
	# Low-level hatch markings, visible even if the cabin loses power.
	_cabin_wall(0)
	for side: float in [-1.,1.]:
		for i in 5:
			_box(Vector3(side*.687,.18+.111*i,.082),Vector3(.055,.071,.028),LIGHT,3)
		_box(Vector3(side*.69,1.94,.07),Vector3(.089,.24,.035),EMBER,1)
	# The missing ceiling cover left a bundle hanging above the fabrication bay.
	_frame = Transform3D.IDENTITY
	_box(Vector3(-.77,2.46,-1.52),Vector3(.85,.067,.52),RUBBER)
	_box(Vector3(-.77,2.408,-1.74),Vector3(.89,.052,.057),STEEL)
	for i in 7:
		_box(Vector3(-1.1+.11*i,2.415,-1.49), Vector3(.061,.07,.31),BRASS if i%3 else STEEL)
	for i in 4:
		var wire: Array[Vector3] = []
		for j in 13:
			var t := j/12.0
			wire.append(Vector3(-1.12+t*1.25,2.43-(.22+.059*i)*sin(PI*t),-1.58+.063*i-.16*t))
		_hose(wire,.019,RUST if i==2 else DARK)
	_box(Vector3(-1.19,2.285,-1.52),Vector3(.092,.46,.5),CERAMIC,0,Basis(Vector3.BACK,-.44))
	_box(Vector3(-1.13,2.13,-1.26),Vector3(.128,.037,.029),EMBER,3)


## Reversible half-panel. The second leaf rotates around Y and shares the mesh.
func _leaf(sealed: bool) -> void:
	_box(Vector3.ZERO,Vector3(.692,2.38,.122),DARK)
	var trim := BRASS if sealed else BLUE
	for face: float in [-1.,1.]:
		_frame = Transform3D(Basis.IDENTITY if face > 0 else Basis(Vector3.UP,PI),Vector3.ZERO)
		_box(Vector3(0,-.44,.068),Vector3(.606,1.25,.035),CERAMIC)
		_box(Vector3(0,.89,.068),Vector3(.606,.49,.035),CERAMIC)
		_box(Vector3(0,.421,.071),Vector3(.6,.382,.056),trim)
		_box(Vector3(0,.421,.104),Vector3(.484,.276,.021),RUBBER)
		_box(Vector3(0,.42,.119),Vector3(.407,.046,.015),EMBER if sealed else LIGHT,3)
		for sign_y: float in [-1.,1.]:
			_box(Vector3(0,1.114*sign_y,.069),Vector3(.628,.067,.04),trim,1 if sealed else 0)
		_box(Vector3(0,-.47,.101),Vector3(.476,.071,.027),trim)
		for j in 4:
			_box(Vector3(0,-.732-.057*j,.094),Vector3(.359,.028,.02),STEEL)
		if sealed:
			for j in 3:
				_box(Vector3(0,-.12+j*.097,.102),Vector3(.42,.041,.041),DARK)
		else:
			_box(Vector3(0,-.141,.089),Vector3(.116,.406,.018),BLUE)
			_box(Vector3(0,-.14,.101),Vector3(.042,.263,.013),LIGHT,3)
	_frame = Transform3D.IDENTITY


func _bed() -> void:
	for side: float in [-1.,1.]:
		for end: float in [-1.,1.]:
			_box(Vector3(side*.366,.16,end*.88),Vector3(.081,.32,.104),STEEL)
			_box(Vector3(side*.366,.042,end*.88),Vector3(.114,.079,.128),RUBBER)
		_box(Vector3(side*.414,.32,0),Vector3(.069,.14,1.99),DARK)
		_box(Vector3(side*.439,.35,0),Vector3(.035,.042,1.85),BRASS)
	_box(Vector3(0,.326,0),Vector3(.81,.091,1.94),STEEL)
	_box(Vector3(0,.403,0),Vector3(.798,.125,1.936),CERAMIC)
	_box(Vector3(.025,.515,-.711),Vector3(.642,.107,.333),BONE,9,Basis(Vector3.UP,-.04))
	for j in 9:
		_box(Vector3(0,.464+.006*sin(j*1.7),-.316+.145*j),Vector3(.827,.091,.141),BLUE,9)
	_box(Vector3(0,.496,-.341),Vector3(.846,.088,.16),BONE,9)
	_box(Vector3(0,.507,.694),Vector3(.842,.075,.34),RUST,9)
	for x: float in [-.277,.277]:
		_box(Vector3(x,.549,.694),Vector3(.057,.018,.35),DARK)


func _shelf() -> void:
	for x: float in [-.516,.516]:
		for z: float in [-.216,.216]:
			_box(Vector3(x,.937,z),Vector3(.067,1.874,.054),STEEL)
			_box(Vector3(x,1.805,z),Vector3(.075,.088,.076),RUST)
	for i in 5:
		_box(Vector3(0,.11+.425*i,0),Vector3(1.116,.056,.498),DARK)
		_box(Vector3(0,.116+.425*i,.247),Vector3(.99,.026,.012),BRASS)
	for side: float in [-1.,1.]:
		for i in 2:
			var p := Vector3(side*.236,.302+.426*i,0)
			_box(p,Vector3(.438,.316,.382),BLUE if i==0 else CERAMIC)
			_box(p+Vector3(0,.097,.01),Vector3(.446,.048,.395),STEEL)
			_box(p+Vector3(0,.014,.197),Vector3(.13,.05,.011),DARK)
	for i in 5:
		var x := -.364+.18*i
		_drum(Vector3(x,1.155,.025),.071,.322,BRASS if i%2 else BLUE)
		_drum(Vector3(x,1.328,.025),.05,.043,RUBBER)
		_drum(Vector3(x,1.192,.025),.072,.081,BONE)
	for i in 8:
		_box(Vector3(-.392+i*.107,1.557,0),Vector3(.093,.281,.316),[RUST,DARK,CERAMIC,BLUE][i%4])
		_box(Vector3(-.392+i*.107,1.612,.16),Vector3(.059,.032,.015),BONE)


func _desk() -> void:
	for x: float in [-.65,.65]:
		for z: float in [-.494,.06]:
			_box(Vector3(x,.384,z),Vector3(.075,.767,.082),STEEL)
		_box(Vector3(x,.05,-.217),Vector3(.092,.072,.666),DARK)
	_box(Vector3(0,.763,-.222),Vector3(1.495,.09,.699),CERAMIC)
	_box(Vector3(0,.746,.133),Vector3(1.47,.037,.016),RUST)
	for j in 2:
		var pos := Vector3(.427,.634-.167*j,-.214)
		_box(pos,Vector3(.362,.144,.565),BLUE)
		_box(pos+Vector3(0,0,.29),Vector3(.131,.028,.027),STEEL)
	_drum(Vector3(-.547,.839,-.35),.108,.06,STEEL)
	_hose([Vector3(-.55,.856,-.355),Vector3(-.58,1.18,-.29),Vector3(-.28,1.2,-.18)],.024,DARK)
	_drum(Vector3(-.277,1.16,-.18),.113,.13,RUST,Basis.IDENTITY,.43)
	_drum(Vector3(-.277,1.091,-.18),.088,.023,BONE)
	_box(Vector3(-.277,1.077,-.18),Vector3(.122,.012,.122),Color("ffdf9a"),3)
	for side: float in [-1.,1.]:
		_box(Vector3(side*.124,.84,-.129),Vector3(.244,.042,.326),BONE,0,Basis(Vector3.BACK,-side*.048))
		for j in 6:
			_box(Vector3(side*.124,.864,-.231+j*.034),Vector3(.156,.007,.007),BLUE,0,Basis(Vector3.BACK,-side*.048))
	_drum(Vector3(-.15,.052,.359),.204,.084,DARK)
	_drum(Vector3(-.15,.233,.359),.052,.366,STEEL)
	_drum(Vector3(-.15,.453,.359),.212,.103,BLUE)


func _planter() -> void:
	_drum(Vector3(0,.186,0),.163,.368,CERAMIC,Basis.IDENTITY,1.32)
	_drum(Vector3(0,.332,0),.222,.057,BRASS)
	_drum(Vector3(0,.371,0),.196,.026,RUBBER)
	for i in 13:
		var side := Basis(Vector3.UP,i*2.4)
		var length := .39+.41*(i%5)/4.
		var tilt := .62-.082*(i%5)
		var turn := side*Basis(Vector3.RIGHT,tilt)
		var tip := Vector3.UP*.368+turn.y*length
		var stem := CylinderMesh.new()
		stem.radial_segments = 5
		stem.rings = 0
		stem.bottom_radius = .061
		stem.top_radius = .003
		stem.height = length
		_part(stem,tip-turn.y*length*.5,Color("3bbc94") if i%2 else Color("267875"),0,turn)
		if i%3==0:
			_box(tip,Vector3(.033,.077,.029),LIGHT,3,turn)


func _case() -> void:
	_box(Vector3(0,.301,0),Vector3(.758,.602,.758),BLUE)
	_box(Vector3(0,.052,0),Vector3(.813,.103,.813),DARK)
	for x: float in [-.367,.367]:
		for z: float in [-.367,.367]:
			_box(Vector3(x,1.012,z),Vector3(.039,.872,.039),STEEL)
	for y: float in [.593,1.437]:
		_box(Vector3(0,y,0),Vector3(.81,.075,.81),DARK)
		_box(Vector3(0,y,.403),Vector3(.715,.018,.01),LIGHT,3)
	_reader(Vector3(0,.38,.392))
	_drum(Vector3(0,.671,0),.305,.09,BRASS)
	for i in 7:
		var turn := Basis(Vector3.UP,i*2.4)*Basis(Vector3.RIGHT,.098*i)
		var h := .527-.045*i
		var start := Vector3.UP*.708 + turn.z*.086
		_drum(start+turn.y*h*.5,.072,h,Color("73ccee") if i%2 else Color("9b93ec"),turn)
		_drum(start+turn.y*(h+.056),.072,.113,CERAMIC,turn,.02)


func _poster() -> void:
	for x: float in [-.43,.43]:
		_box(Vector3(x,.504,0),Vector3(.046,1.0,.058),STEEL)
		_box(Vector3(x,.027,0),Vector3(.126,.051,.245),DARK)
	_box(Vector3(0,1.367,0),Vector3(1.06,1.046,.067),DARK)
	_box(Vector3(0,1.367,.036),Vector3(.998,.973,.021),BONE)
	_box(Vector3(0,1.412,.053),Vector3(.921,.738,.016),BONE,10)
	for i in 4:
		_box(Vector3(-.376+i*.156,.965,.053),Vector3(.128,.015,.01),BLUE)


## The lost pod's tool locker: a leaning cabinet with its door hanging open. The tools are gone; their
## outlines are still painted inside, which is what gets scanned.
func _locker() -> void:
	var lean := Transform3D(Basis(Vector3.BACK,.07)*Basis(Vector3.RIGHT,-.05),Vector3(-.18,-.04,-.05))
	_frame = lean
	_box(Vector3(0,.86,-.24),Vector3(.98,1.62,.07),DARK)
	for side: float in [-1.,1.]:
		_box(Vector3(side*.48,.86,0),Vector3(.075,1.64,.52),CERAMIC)
		_box(Vector3(side*.52,.86,.02),Vector3(.02,1.1,.07),RUST)
		_box(Vector3(side*.43,.86,.262),Vector3(.05,1.52,.03),STEEL)
	for y: float in [.06,1.66]:
		_box(Vector3(0,y,0),Vector3(1.04,.1,.56),CERAMIC)
	_box(Vector3(0,1.58,.272),Vector3(.62,.1,.025),RUST,1)
	_box(Vector3(0,.44,.02),Vector3(.9,.035,.44),STEEL)
	for i in 4:
		_drum(Vector3(-.3+i*.2,1.42,-.17),.016,.12,STEEL,FRONT)
	# Outlines on the back wall: a pick, a maul and a sickle.
	var paint := Basis(Vector3.BACK,.12)
	_box(Vector3(-.27,1.02,-.202),Vector3(.026,.52,.008),BONE,0,paint)
	_box(Vector3(-.3,1.27,-.202),Vector3(.25,.034,.008),BONE,0,paint)
	_box(Vector3(0,.96,-.202),Vector3(.036,.6,.008),BONE,0,paint)
	_box(Vector3(-.04,1.27,-.202),Vector3(.2,.1,.008),BONE,0,paint)
	_box(Vector3(.27,.8,-.202),Vector3(.032,.2,.008),BONE)
	for i in 7:
		var a := -.5+i*.52
		_box(Vector3(.27-.12*cos(a)+.12,1.02+.13*sin(a),-.202),Vector3(.03,.085,.008),BONE,0,Basis(Vector3.BACK,a))
	# A dropped tray, and spares nobody took.
	_box(Vector3(.05,.17,.12),Vector3(.74,.13,.36),BLUE,0,Basis(Vector3.UP,.13))
	_drum(Vector3(-.12,.51,.06),.05,.09,BRASS)
	_box(Vector3(.2,.5,.03),Vector3(.22,.085,.16),RUST,0,Basis(Vector3.UP,.4))
	# The door, sprung off its lower hinge.
	_frame = lean*Transform3D(Basis(Vector3.UP,1.95)*Basis(Vector3.BACK,-.06),Vector3(.52,.0,.27))
	_box(Vector3(-.46,.87,0),Vector3(.92,1.5,.055),CERAMIC)
	_box(Vector3(-.46,.87,.034),Vector3(.74,1.27,.014),DARK)
	_box(Vector3(-.46,1.27,.046),Vector3(.5,.26,.012),BLUE,2)
	_box(Vector3(-.46,.79,.046),Vector3(.5,.42,.01),BONE,4)
	for y: float in [.35,1.42]:
		_drum(Vector3(0,y,0),.035,.16,STEEL)
	_box(Vector3(-.84,.9,.05),Vector3(.05,.2,.05),RUST)
	_frame = Transform3D.IDENTITY
	_box(Vector3(.52,.03,.62),Vector3(.44,.05,.1),STEEL,0,Basis(Vector3.UP,.7))


## Supply case (CacheVisual): skids, a ribbed ivory tub and the marker mast.
func _supply_case() -> void:
	for side: float in [-1.,1.]:
		_box(Vector3(side*.33,.045,0),Vector3(.12,.11,.74),RUBBER)
		_box(Vector3(side*.5,.31,0),Vector3(.045,.4,.5),_tint)
		_box(Vector3(side*.535,.34,0),Vector3(.03,.05,.24),STEEL)
		for z: float in [-1.,1.]:
			_box(Vector3(side*.46,.31,z*.27),Vector3(.1,.46,.1),DARK)
		_drum(Vector3(side*.26,.5,.325),.03,.09,STEEL)
	_box(Vector3(0,.13,0),Vector3(.98,.08,.6),DARK)
	_box(Vector3(0,.31,.285),Vector3(.9,.4,.05),BONE)
	_box(Vector3(0,.31,-.285),Vector3(.9,.4,.05),BONE)
	_box(Vector3(0,.31,0),Vector3(.88,.32,.52),RUBBER)
	_box(Vector3(0,.39,.313),Vector3(.58,.075,.014),_tint)
	_box(Vector3(-.1,.27,.313),Vector3(.3,.12,.012),BONE,4)
	_reader(Vector3(.26,.2,.3))
	# What the foam held.
	for i in 3:
		_box(Vector3(-.28+i*.28,.475,0),Vector3(.2,.012,.36),DARK)
	# Mast: rod, pennant and lamp.
	_drum(Vector3(-.47,2.1,-.33),.024,3.6,STEEL)
	_box(Vector3(-.47,.4,-.33),Vector3(.09,.12,.09),DARK)
	_box(Vector3(-.12,3.55,-.33),Vector3(.68,.44,.014),_tint)
	_box(Vector3(-.12,3.55,-.33),Vector3(.6,.1,.022),BONE)
	_drum(Vector3(-.47,3.92,-.33),.085,.08,DARK)
	_box(Vector3(-.47,4.07,-.33),Vector3(.13,.2,.13),Color("ffb347"),3)
	_box(Vector3(-.47,4.07,-.33),Vector3(.13,.2,.13),Color("ffb347"),3,Basis(Vector3.UP,PI*.25))
	_drum(Vector3(-.47,4.2,-.33),.08,.05,DARK)


## The lid, hinged along its back edge.
func _supply_lid() -> void:
	_box(Vector3(0,.045,.3),Vector3(.98,.09,.64),BONE)
	_box(Vector3(0,.1,.3),Vector3(.66,.025,.4),_tint)
	for side: float in [-1.,1.]:
		_box(Vector3(side*.43,.055,.3),Vector3(.09,.115,.67),DARK)
		_box(Vector3(side*.26,.02,.632),Vector3(.09,.1,.03),STEEL)
	_box(Vector3(0,.116,.3),Vector3(.32,.008,.16),BONE,4)
	_box(Vector3(0,-.004,.3),Vector3(.84,.012,.5),RUBBER)
