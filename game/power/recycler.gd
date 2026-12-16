class_name SalvageRecycler
extends Machine
## Manual input only. No logistics link can accidentally feed this a tool.
const SHELL := Color("e2e5d7")
const SAFETY := Color("f68a26")
const RAIL := Color("8097a8")
const DARK := Color("213445")
const STRIP := Color("4cdad0")
const SLIDE := 0.39
static var _fixed: ArrayMesh
static var _ram: ArrayMesh
var _press: MeshInstance3D
var _item := ""
var _quantity := 1
var _blocked := ""
var _batch: SurfaceTool


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _fixed == null:
		_make_meshes()
	var body := MeshInstance3D.new()
	body.mesh = _fixed
	add_child(body)
	_press = MeshInstance3D.new()
	_press.mesh = _ram
	add_child(_press)
	set_process(true)


func _process(delta: float) -> void:
	if not powered and _light_state == 0 and is_zero_approx(_press.position.y) and progress == 0.0:
		return
	delta = visual_step(delta)
	if delta <= 0.0:
		return
	var depth := smoothstep(.15, .78, progress) * (1.0 - smoothstep(.78, 1.0, progress))
	_press.position.y = move_toward(_press.position.y, -SLIDE * depth, delta * 1.5)
	if int(powered) != _light_state:
		_light_state = int(powered)
		_update_hum()


func serialize_entity() -> Dictionary:
	var data := super.serialize_entity()
	data["feed"] = _item
	return data


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	_item = str(data.get("feed", ""))


func link_input_for(_item_id: String) -> String:
	return ""


func is_transfer_source() -> bool:
	return true


func pre_tick(_delta: float) -> void:
	var feed := _inv(get_input_inventory_id())
	var out := _inv(get_output_inventory_id())
	_wants_power = false
	_blocked = "Insert salvage"
	if feed == null or out == null:
		return
	var next := str(feed.get_slot(0).get("id", ""))
	if next != _item:
		_item = next
		progress = 0.0
	if _item.is_empty():
		return
	var yields: Dictionary = machine_def.params.returns.get(_item, {})
	_quantity = int(machine_def.params.batch.get(_item, 1))
	if yields.is_empty():
		_blocked = "Cannot recycle this item"
	elif feed.count_of(_item) < _quantity:
		_blocked = "Needs %d %s" % [_quantity, Content.item_name(_item)]
	elif not out.can_add_all(yields):
		_blocked = "Output full"
	else:
		_blocked = ""
		_wants_power = true


func machine_tick(delta: float) -> void:
	if not _wants_power or not powered:
		set_status(_work_status(_blocked))
	else:
		var yields: Dictionary = machine_def.params.returns[_item]
		var names := PackedStringArray()
		for id: String in yields:
			names.append("%d %s" % [yields[id], Content.item_name(id)])
		set_status("Recovering   ·   " + ", ".join(names))
		progress += delta / machine_def.work_time
		if progress >= 1.0:
			var out := _inv(get_output_inventory_id())
			if out.can_add_all(yields) and world.inventory.server_take(get_input_inventory_id(), {_item: _quantity}):
				for id: String in yields:
					out.add(id, int(yields[id]))
				world.inventory.server_changed(out.inventory_id)
			progress = 0.0
	_auto_transfer(delta)


func _box(at: Vector3, size: Vector3, col: Color, angle := 0.0) -> void:
	var part := BoxMesh.new()
	part.size = size
	var a := part.get_mesh_arrays()
	var rot := Basis(Vector3.BACK, angle)
	for i: int in a[Mesh.ARRAY_INDEX]:
		_batch.set_color(col)
		_batch.set_normal(rot * a[Mesh.ARRAY_NORMAL][i])
		_batch.add_vertex(at + rot * a[Mesh.ARRAY_VERTEX][i])


func _finish() -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.metallic = .33
	mat.roughness = .53
	_batch.index()
	_batch.set_material(mat)
	return _batch.commit()


func _make_meshes() -> void:
	_batch = SurfaceTool.new()
	_batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(Vector3(0,.29,0), Vector3(1.58,.46,1.08), DARK)
	_box(Vector3(0,.51,0), Vector3(1.73,.13,1.19), RAIL)
	_box(Vector3(0,.94,-.4), Vector3(1.48,.86,.26), DARK)
	_box(Vector3(0,1.54,0), Vector3(1.72,.39,1.12), SHELL)
	_box(Vector3(0,1.73,0), Vector3(1.29,.12,.86), DARK)
	_box(Vector3(0,.29,.55), Vector3(.99,.28,.08), SHELL)
	_box(Vector3(0,.34,.60), Vector3(.72,.08,.045), DARK)
	_box(Vector3(0,1.54,.566), Vector3(1.02,.2,.04), DARK)
	for side in [-1,1]:
		_box(Vector3(.70*side,.91,0), Vector3(.22,1.06,1.0), SAFETY)
		_box(Vector3(.69*side,.95,.52), Vector3(.105,.81,.086), RAIL)
		_box(Vector3(.68*side,.115,0), Vector3(.32,.22,1.15), SHELL)
		for i in 5:
			_box(Vector3(.816*side,.68+i*.11,0), Vector3(.04,.052,.67), DARK)
	for i in 9:
		_box(Vector3(-.417+i*.104,1.54,.594), Vector3(.055,.166,.02), SAFETY, -.39)
	_box(Vector3(.663,1.54,.57), Vector3(.16,.066,.03), STRIP)
	_fixed = _finish()
	_batch = SurfaceTool.new()
	_batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(Vector3(0,1.39,.145), Vector3(.49,.65,.43), RAIL)
	_box(Vector3(0,1.108,.14), Vector3(1.1,.16,.81), DARK)
	_box(Vector3(0,1.116,.55), Vector3(1.07,.07,.035), SAFETY)
	for i in 7:
		_box(Vector3(-.45+.15*i,1.013,.13), Vector3(.091,.075,.71), RAIL)
	_ram = _finish()
	_batch = null


static func clear_cache() -> void:
	_fixed = null
	_ram = null
