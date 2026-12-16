extends Node3D
## Small fauna and a fixed budget of nearby instrument lights. Visual clients only.
const CELL := 10.0
const PER_CELL := 6
const LAMP_RANGE := 16.0
const COLORS := {
	"base_console":Color("75edff"), "oxygenator":Color("70aaff"),
	"research_terminal":Color("7cffba"), "smelter":Color("ff974f"),
	"arc_furnace":Color("ff8045"), "fabricator":Color("ffcf8a"),
	"weather_station":Color("7bf8cd"), "bioreactor":Color("c1ff73")
}
var _env: GameEnvironment
var _world: World
var _flock: MultiMeshInstance3D
var _mat: ShaderMaterial
var _lights: Array[OmniLight3D] = []
var _last := Vector3.INF
var _cell := Vector2i(100000,100000)
var _count := -1
var _wait := 0.0


func setup(env: GameEnvironment) -> void:
	_env = env
	_world = World.of(env)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://game/environment/shaders/ribbonwing.gdshader")
	_flock = MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = wing_mesh()
	batch.mesh.surface_set_material(0,_mat)
	batch.instance_count = 9*PER_CELL
	batch.visible_instance_count = 0
	_flock.multimesh = batch
	_flock.extra_cull_margin = 3
	_flock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flock)
	for i in 2:
		var lamp := OmniLight3D.new()
		lamp.shadow_enabled = false
		lamp.visible = false
		lamp.omni_range = 3.85
		lamp.light_specular = .32
		add_child(lamp)
		_lights.append(lamp)


static func wing_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: int in [-1,1]:
		# Two overlapping lobes, a pointed tail and a pair of feelers.
		var outline := PackedVector2Array([Vector2(.012,-.05),Vector2(.107,-.11),
			Vector2(.151,-.124),Vector2(.173,-.11),Vector2(.17,-.07),
			Vector2(.144,-.021),Vector2(.098,.002),Vector2(.133,.03),
			Vector2(.112,.066),Vector2(.092,.069),Vector2(.056,.146),
			Vector2(.054,.077),Vector2(.032,.07),Vector2(.009,.024)])
		for i in outline.size()-1:
			for point: Vector2 in [Vector2(.009,-.004),outline[i],outline[i+1]]:
				st.set_uv(Vector2(point.x/.173, .5+point.y*3.2))
				st.add_vertex(Vector3(side*point.x,0,point.y))
		for point: Vector2 in [Vector2(0,-.079),Vector2(.015,-.012),Vector2(0,.109),
				Vector2(.002,-.052),Vector2(.007,-.055),Vector2(.048,-.127)]:
			st.set_uv(Vector2(0,-1 if point.y>.05 else -.25))
			st.add_vertex(Vector3(point.x*side,.011,point.y))
	st.generate_normals()
	var mesh := st.commit()
	return mesh


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _world == null or not _world.is_configured():
		return
	var p := cam.global_position
	_wait -= delta
	if _wait>0 and p.distance_squared_to(_last)<9:
		return
	_wait = .24
	_last = p
	var night := clampf(_env.get_night_glow(),0,1)
	_light_pool(p,night)
	_mat.set_shader_parameter("night",night)
	_mat.set_shader_parameter("wind",_env.storm_amount)
	var count := roundi(PER_CELL*clampf(_env._particle_density,0,1))
	_flock.visible = count>0 and _env.storm_amount<.7 and not _world.is_sheltered(p)
	if not _flock.visible:
		return
	var cell := Vector2i(floori(p.x/CELL),floori(p.z/CELL))
	if cell == _cell and _count==count:
		return
	_cell = cell
	_count = count
	var n := 0
	var rng := RandomNumberGenerator.new()
	for x in range(cell.x-1,cell.x+2):
		for z in range(cell.y-1,cell.y+2):
			rng.seed = hash(Vector3i(x,_env.world_seed,z))
			for i in count:
				var a := (x+rng.randf())*CELL
				var b := (z+rng.randf())*CELL
				var h := rng.randf_range(.72,2.18)
				var seed_color := Color(rng.randf(),rng.randf(),rng.randf(),rng.randf())
				var biome := _env.get_biome_id(a,b)
				if biome != "grove" and (biome != "meadow" or i%2!=0):
					continue
				var at := Vector3(a,_env.get_height(a,b)+h,b)
				if _world.is_sheltered(at):
					continue
				_flock.multimesh.set_instance_transform(n,Transform3D(Basis(),at))
				_flock.multimesh.set_instance_custom_data(n,seed_color)
				n += 1
	_flock.multimesh.visible_instance_count = n


func _light_pool(p: Vector3, night: float) -> void:
	var first: Machine
	var second: Machine
	var nearest := LAMP_RANGE*LAMP_RANGE
	var next := nearest
	if night>.01 and _world.power != null:
		for m in _world.power.get_machines():
			if m.machine_def == null or not COLORS.has(m.machine_def.id):
				continue
			if not m.powered and not m is BaseConsole:
				continue
			var d := m.global_position.distance_squared_to(p)
			if d<nearest:
				second = first
				next = nearest
				first = m
				nearest = d
			elif d<next:
				second = m
				next = d
	for i in _lights.size():
		var m := first if i==0 else second
		var lamp := _lights[i]
		lamp.visible = m != null
		if m != null:
			lamp.global_position = m.to_global(Vector3(0,1.48,.68))
			lamp.light_color = COLORS[m.machine_def.id]
			lamp.light_energy = night*1.45*(1.0-smoothstep(9.0,LAMP_RANGE,p.distance_to(m.global_position)))
