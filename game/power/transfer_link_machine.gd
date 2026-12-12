class_name TransferLinkMachine
extends Machine
## Transfer link: while powered moves items from one machine or crate ("from": entity id; its output
## buffer, a crate's contents) to another ("to"; where Machine.link_input_for accepts them), at
## params.items_per_second, optionally only one item ("item"). Both ends must be within params.reach.
## A new link picks the nearest source and the nearest other target itself; players re-pick in its
## screen. Clients draw a beam to each end.

const FROM_KEY := "from"
const TO_KEY := "to"
const ITEM_KEY := "item"
const BEAM_HEIGHT := 0.9
const BEAM_RADIUS := 0.025

var _timer: float = 0.0
var _beams: MeshInstance3D
var _drawn: String = "-"


func is_configurable() -> bool:
	return true


func get_reach() -> float:
	return float(machine_def.params.get("reach", 0.0)) if machine_def else 0.0


func get_from_id() -> int:
	return int(get_settings().get(FROM_KEY, 0))


func get_to_id() -> int:
	return int(get_settings().get(TO_KEY, 0))


func get_item_filter() -> String:
	return str(get_settings().get(ITEM_KEY, ""))


## Machines within reach a link can connect (not links or poles), nearest first. Every peer.
func get_candidates() -> Array[Machine]:
	var out: Array[Machine] = []
	if world == null or world.power == null:
		return out
	for m: Machine in world.power.get_machines():
		if m == self or m is TransferLinkMachine or m is PoleMachine or m.machine_def == null:
			continue
		if m.global_position.distance_to(global_position) <= get_reach():
			out.append(m)
	out.sort_custom(func(a: Machine, b: Machine) -> bool:
		return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return out


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	if world != null and world.power != null:
		world.power.networks_changed.connect(func() -> void: _drawn = "-")
	if is_server() and settings_text == "":
		_auto_connect()


func _auto_connect() -> void:
	var from := 0
	var to := 0
	for m: Machine in get_candidates():
		if from == 0 and m.link_output_id() != "" and not (m is StorageMachine):
			from = m.entity_id
	for m: Machine in get_candidates():
		if m.entity_id != from and to == 0 and (m is StorageMachine or (m.machine_def.input_slots > 0)):
			to = m.entity_id
	if from != 0 and to != 0:
		_apply_settings({FROM_KEY: from, TO_KEY: to, ITEM_KEY: ""})


func validate_settings(_player_key: String, data: Dictionary) -> Dictionary:
	var from := int(data.get(FROM_KEY, 0))
	var to := int(data.get(TO_KEY, 0))
	var item := str(data.get(ITEM_KEY, ""))
	if from == to and from != 0:
		return {"error": "Pick two different machines"}
	var ids: Array[int] = []
	for m: Machine in get_candidates():
		ids.append(m.entity_id)
	if (from != 0 and not ids.has(from)) or (to != 0 and not ids.has(to)):
		return {"error": "Out of reach"}
	if item != "" and not Content.has_item(item):
		return {"error": "Unknown item"}
	return {FROM_KEY: from, TO_KEY: to, ITEM_KEY: item}


func _end(id: int) -> Machine:
	if id == 0 or world == null or world.power == null:
		return null
	var m := world.power.get_machine(id)
	return m if m != null and m.global_position.distance_to(global_position) <= get_reach() else null


## Server: the item and target inventory of the next move ({} = nothing to move).
func _next_move(src: Machine, dst: Machine) -> Dictionary:
	var from_id := src.link_output_id()
	var inv := _inv(from_id) if from_id != "" else null
	if inv == null:
		return {}
	var filter := get_item_filter()
	for s: Dictionary in inv.slots:
		if s.is_empty():
			continue
		var item := str(s["id"])
		if filter != "" and item != filter:
			continue
		var to_id := dst.link_input_for(item)
		if to_id != "" and to_id != from_id:
			return {"item": item, "from": from_id, "to": to_id}
	return {}


func pre_tick(_delta: float) -> void:
	var src := _end(get_from_id())
	var dst := _end(get_to_id())
	_wants_power = src != null and dst != null and not _next_move(src, dst).is_empty()


func machine_tick(delta: float) -> void:
	var src := _end(get_from_id())
	var dst := _end(get_to_id())
	if src == null or dst == null:
		set_status("Pick where from and where to")
		return
	var move := _next_move(src, dst)
	if move.is_empty():
		set_status("Waiting for items")
		return
	if not powered:
		set_status("No power")
		return
	_timer += delta
	var interval := 1.0 / maxf(0.01, float(machine_def.params.get("items_per_second", 1.0)))
	var moved := 0
	while _timer >= interval and not move.is_empty():
		_timer -= interval
		moved += _move_items(str(move["from"]), str(move["to"]), str(move["item"]), 1)
		move = _next_move(src, dst)
	if moved > 0:
		set_status("Moving items (%s)" % (Machine.item_label(get_item_filter()) if get_item_filter() != "" else "anything"))


# --- visuals (clients) ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	super._process(delta)
	if settings_text != _drawn:
		_drawn = settings_text
		_draw_beams()


func _draw_beams() -> void:
	if _beams == null:
		_beams = MeshInstance3D.new()
		_beams.name = "Beams"
		_beams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beams.material_override = load(PowerService.LINK_MATERIAL) as Material
		add_child(_beams)
	var mesh := ImmediateMesh.new()
	var a := Vector3.UP * BEAM_HEIGHT
	var any := false
	for id: int in [get_from_id(), get_to_id()]:
		var m := world.power.get_machine(id) if world != null and world.power != null and id != 0 else null
		if m == null:
			continue
		var b := to_local(m.global_position) + Vector3.UP * BEAM_HEIGHT
		_add_tube(mesh, a, b)
		any = true
	_beams.mesh = mesh if any else null


static func _add_tube(mesh: ImmediateMesh, a: Vector3, b: Vector3) -> void:
	var d := b - a
	if d.length() < 0.01:
		return
	var side := d.cross(Vector3.UP).normalized() * BEAM_RADIUS
	if side.length() < 0.001:
		side = Vector3.RIGHT * BEAM_RADIUS
	var up := side.cross(d).normalized() * BEAM_RADIUS
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for off: Vector3 in [side, up]:
		for v: Vector3 in [a - off, a + off, b + off, a - off, b + off, b - off]:
			mesh.surface_add_vertex(v)
	mesh.surface_end()
