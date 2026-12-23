extends MeshInstance3D
## A woven nursery with a wax-lined dew cup. All blades and stems share one surface.
var _st := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()


func _tri(a: Vector3, b: Vector3, c: Vector3, pigment: Color) -> void:
	_st.set_color(pigment)
	_st.add_vertex(a)
	_st.add_vertex(b)
	_st.add_vertex(c)


func _strip(a: Vector3, b: Vector3, c: Vector3, d: Vector3, pigment: Color) -> void:
	_tri(a,b,c,pigment)
	_tri(a,c,d,pigment)


func build(origin: Vector3, w: World) -> void:
	global_position = Vector3(origin.x,w.get_height(origin.x,origin.z),origin.z)
	_rng.seed = hash(Vector2(origin.x,origin.z))
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring: Array[Vector3] = []
	for i in 48:
		var at := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/48.0)*(1.47+.095*sin(i*.52)+.075*cos(i*.91))
		at.y = w.get_height(origin.x+at.x,origin.z+at.z)-global_position.y
		ring.append(at)
	for i in 48:
		var a := ring[i]
		var b := ring[(i+1)%48]
		var out_dir := Vector3(a.x,0,a.z).normalized()
		var side := out_dir.cross(Vector3.UP)
		# The same end point is shared by adjacent segments of each reed.
		var ob := Vector3(b.x,0,b.z).normalized()
		var peak := .53+.35*sin(TAU*i/16.)+.12*cos(TAU*i/8.)
		for j in 5:
			var x := a+Vector3.UP*(.025+j*.029+peak*.055)+out_dir*(.05*sin(i*PI/2+j*2.)-.036*j)
			var y := b+Vector3.UP*(.025+j*.029+peak*.055)+ob*(.05*sin((i+1)*PI/2+j*2.)-.036*j)
			var straw := Color("6e432c").lerp(Color("ab7844"),.5+.47*cos(i*.31+j*1.7))
			_strip(x-Vector3.UP*.038,y-Vector3.UP*.038,y+Vector3.UP*.005,x+Vector3.UP*.005,straw.darkened(.3))
			_strip(x+Vector3.UP*.005,y+Vector3.UP*.005,y-ob*.065,x-out_dir*.065,straw)
		# Tapered leaves form the outer skirt and pad the inner edge.
		for j in 4:
			var root := a+side*(_rng.randf()-.5)*.22-out_dir*(.17 if j==0 else 0.)
			var len := _rng.randf_range(.21,.48)
			var tip := root+Vector3.UP*(.07+len*peak*.5)+out_dir*(len if j!=0 else -len*.82)+side*.22
			var ridge := root.lerp(tip,.44)+Vector3.UP*(.06+.13*peak)
			var wing := side*_rng.randf_range(.05,.135)
			var tint := Color("226251").lerp(Color("cc9e46"),_rng.randf()*.86)
			for sign_side in [-1.,1.]:
				var edge := ridge+wing*float(sign_side)-Vector3.UP*.065
				_tri(root,edge,ridge,tint.darkened(.38))
				_tri(ridge,edge,tip,tint.darkened(.09 if sign_side<0 else .28))
		var u := Vector3.RIGHT.rotated(Vector3.UP,TAU*(i+1)/48.0)
		var lip := out_dir*(.37+.024*sin(i*PI/4))+Vector3.UP*.11
		var end := u*(.37+.024*sin((i+1)*PI/4))+Vector3.UP*.11
		_strip(out_dir*.52-Vector3.UP*.16,u*.52-Vector3.UP*.16,end,lip,Color("285947"))
		_strip(lip,end,end-u*.048,lip-out_dir*.048,Color("7fbd7a"))
		var water_a := out_dir*.353+Vector3.UP*.097
		var water_b := u*.353+Vector3.UP*.097
		_strip(water_a,water_b,water_b-u*.07,water_a-out_dir*.07,Color("298987"))
		_tri(Vector3.UP*.097,water_a-out_dir*.07,water_b-u*.07,Color("145061"))
		if i%3==0:
			var foot := lip-out_dir*.012-Vector3.UP*.023
			var ridge := foot+out_dir*.09+Vector3.UP*.046
			var tip := foot+out_dir*(.21+.05*sin(i)) + Vector3.UP*(.022+.063*cos(i))
			for direction in [-1.,1.]:
				var edge := ridge+side*.113*float(direction)-Vector3.UP*.04
				_tri(foot,ridge,edge,Color("588e54"))
				_tri(edge,ridge,tip,Color("85b966") if direction>0 else Color("437351"))
	_st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = .62
	_st.set_material(mat)
	mesh = _st.commit()
	_st = null
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 46.0
	visibility_range_end_margin = 3.0
