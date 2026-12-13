class_name FieldStation
extends Machine
## Relay discoveries use the local chart. Healing and power allocation stay on the host.
@export var medical := false
const STEEL := Color("456075")
const FRAME := Color("172f40")
const PORCELAIN := Color("cfddd9")
const SIGNAL := Color("ff7429")
const MINT := Color("38f4c6")
const LENS := Color("65cffa")

static var _models: Dictionary = {}
var _rotor: MeshInstance3D
var _speed := 0.0
var _phase := 0.0
var _cycle := 0.0
var _batch: SurfaceTool


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if not _models.has(medical):
		_models[medical] = [_body(), _head()]
	var chassis := MeshInstance3D.new()
	chassis.mesh = _models[medical][0]
	add_child(chassis)
	_rotor = MeshInstance3D.new()
	_rotor.mesh = _models[medical][1]
	_rotor.position.y = 1.06 if medical else 1.53
	add_child(_rotor)
	set_process(true)


func pre_tick(_delta: float) -> void:
	_wants_power = true


func machine_tick(delta: float) -> void:
	if not powered:
		_cycle = 0.0
		set_status("No power")
		return
	if not medical:
		set_status("Tracking minerals on survey map")
		return
	_cycle += delta
	var interval := float(machine_def.params.interval)
	if _cycle < interval:
		return
	_cycle = fmod(_cycle, interval)
	var active := false
	for p: Player in world.players.get_all_players():
		var key := p.player_key
		if world.survival.is_dead(key) or p.global_position.distance_to(global_position) > float(machine_def.params.radius):
			continue
		var hp := float(world.survival.get_stats(key).get("health", 0.0))
		var amount := minf(float(machine_def.params.heal), float(machine_def.params.ceiling) - hp)
		if amount > 0.0 and hp > 0.0:
			world.survival.server_apply_effects(key, {"health": amount})
			active = true
	set_status("Restoring health" if active else "Ready")


## Called only by the open chart. One nearest live deposit per resource type per relay.
func deposits(key: String) -> Dictionary:
	var hits := {}
	if medical or not powered or world == null:
		return hits
	var radius := float(machine_def.params.radius)
	var source := world.gathering
	for id in source.get_node_ids():
		if not source.is_node_alive(id):
			continue
		var def := source.get_node_def(id)
		if def.tool_kind != "pickaxe" or def.id == "rock":
			continue
		var point := source.get_node_position(id)
		var dist := point.distance_squared_to(global_position)
		if dist > radius * radius or not world.story.explored(key, point):
			continue
		if hits.has(def.id) and global_position.distance_squared_to(hits[def.id]) <= dist:
			continue
		hits[def.id] = point
	return hits


func _process(delta: float) -> void:
	if _rotor == null:
		return
	_speed = move_toward(_speed, 1.0 if powered else 0.0, delta * 1.8)
	if _speed <= 0.0:
		return
	_phase = fmod(_phase + delta * _speed * 1.9, TAU)
	if medical:
		_rotor.position.y = 1.06 + 0.34 * sin(_phase)
	else:
		_rotor.rotation.y = _phase


# Batch the fixed and moving geometry separately. Both meshes are shared across the base.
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


func _body() -> ArrayMesh:
	_begin()
	_drum(0.08, 0.55, 0.16, FRAME, 0.9)
	_drum(0.195, 0.48, 0.07, STEEL)
	_drum(0.36, 0.46, 0.26, PORCELAIN, 0.91)
	_drum(0.51, 0.42, 0.05, MINT if medical else SIGNAL)
	_drum(0.57, 0.43, 0.08, FRAME)
	for i in 8:
		_bar(Vector3(0,0.33,0.45), Vector3(0.06,0.21,0.035), STEEL, i * PI/4)
	if medical:
		_drum(1.08, 0.23, 0.96, STEEL)
		_drum(1.59, 0.44, 0.11, FRAME)
		_drum(1.77, 0.46, 0.25, PORCELAIN, 0.95)
		_drum(1.92, 0.43, 0.06, MINT)
		for i in 4:
			var yaw := i * PI * 0.5
			_bar(Vector3(0,1.06,0.39),Vector3(0.065,0.95,0.075),FRAME,yaw + PI/4)
			_bar(Vector3(0,1.07,0.233),Vector3(0.11,0.91,0.022),MINT,yaw)
			_bar(Vector3(0,1.77,0.457),Vector3(0.18,0.06,0.024),FRAME,yaw)
			_bar(Vector3(0,1.77,0.461),Vector3(0.06,0.18,0.024),FRAME,yaw)
	else:
		_drum(0.93, 0.21, 0.68, STEEL, 0.62)
		_drum(1.12, 0.18, 0.09, SIGNAL)
		_drum(1.23, 0.22, 0.09, FRAME)
		for i in 3:
			_bar(Vector3(0,0.82,0.21),Vector3(0.086,0.49,0.09), FRAME, i * TAU/3)
			_bar(Vector3(0,0.88,0.26),Vector3(0.034,0.27,0.02), LENS, i * TAU/3)
	return _end()


func _head() -> ArrayMesh:
	_begin()
	if medical:
		_drum(0,0.325,0.115,FRAME)
		_drum(0,0.332,0.043,MINT)
	else:
		_drum(-0.17,0.14,0.25,FRAME)
		_bar(Vector3.ZERO,Vector3(1.03,0.35,0.16),PORCELAIN)
		_bar(Vector3(0,0,0.082),Vector3(0.97,0.31,0.04),FRAME)
		for i in 11:
			_bar(Vector3((i-5)*0.084,0,0.112),Vector3(0.046,0.22,0.022),LENS if i % 3 == 0 else STEEL)
		for s: float in [-1.0,1.0]:
			_bar(Vector3(0.5*s,0,0),Vector3(0.066,0.405,0.217),SIGNAL)
			_bar(Vector3(0.32*s,0.26,0),Vector3(0.018,0.22,0.018),FRAME)
			_bar(Vector3(0.32*s,0.374,0),Vector3(0.037,0.054,0.037),SIGNAL)
	return _end()
