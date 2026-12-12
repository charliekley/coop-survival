class_name ProcessorMachine
extends Machine
## Smelter-like processor: consumes a station recipe's inputs and outputs while powered.

var recipe_id: String = ""
var _blocked_full: bool = false


func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["recipe_id"] = recipe_id
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	recipe_id = str(data.get("recipe_id", ""))


func is_transfer_source() -> bool:
	return true


func _recipe_ready(r: RecipeDef) -> bool:
	var inv := _inv(get_input_inventory_id())
	var out := _inv(get_output_inventory_id())
	if inv == null or out == null or not inv.has_items(r.inputs):
		return false
	if not out.can_add_all(r.outputs):
		_blocked_full = true
		return false
	return true


func pre_tick(_delta: float) -> void:
	_blocked_full = false
	if recipe_id != "":
		var cur := Content.get_recipe(recipe_id)
		if cur != null and _recipe_ready(cur):
			_wants_power = true
			return
		recipe_id = ""
		progress = 0.0
	for r: RecipeDef in Content.recipes_for_station(machine_def.station):
		if _recipe_ready(r):
			recipe_id = r.id
			break
	_wants_power = recipe_id != ""


func machine_tick(delta: float) -> void:
	var blocked := ""
	if recipe_id == "":
		blocked = "Output full" if _blocked_full else "Idle"
	elif powered:
		var r := Content.get_recipe(recipe_id)
		progress += delta / maxf(0.01, r.craft_time * machine_def.work_time)
		if progress >= 1.0:
			_finish(r)
	set_status(_work_status(blocked))
	_auto_transfer(delta)


func _finish(r: RecipeDef) -> void:
	progress = 0.0
	recipe_id = ""
	if not world.inventory.server_take(get_input_inventory_id(), r.inputs):
		return
	var out := _inv(get_output_inventory_id())
	for item: Variant in r.outputs:
		out.add(str(item), int(r.outputs[item]))
	world.inventory.server_changed(out.inventory_id)


func accepts_from(src: Machine, item_id: String) -> String:
	if not (src is ExtractorMachine):
		return ""
	var inv := _inv(get_input_inventory_id())
	if inv == null or inv.space_for(item_id) <= 0:
		return ""
	for r: RecipeDef in Content.recipes_for_station(machine_def.station):
		if r.inputs.has(item_id):
			return get_input_inventory_id()
	return ""


func link_input_for(item_id: String) -> String:
	var inv := _inv(get_input_inventory_id())
	if inv == null or inv.space_for(item_id) <= 0:
		return ""
	for r: RecipeDef in Content.recipes_for_station(machine_def.station):
		if r.inputs.has(item_id):
			return get_input_inventory_id()
	return ""
