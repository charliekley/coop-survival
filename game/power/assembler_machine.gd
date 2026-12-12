class_name AssemblerMachine
extends Machine
## Assembler: crafts one player-chosen recipe (settings {"recipe": id}; stations in params.stations)
## on its own while powered. Ingredients come from its input slots first, then from storage crates
## within params.storage_radius ("linked storage"); results go to its output slots and from there are
## pushed into the nearest crate (or a machine that takes them) like any processor's output.

const RECIPE_KEY := "recipe"

var _blocked: String = ""


func is_configurable() -> bool:
	return true


func get_recipe_id() -> String:
	return str(get_settings().get(RECIPE_KEY, ""))


func get_recipe() -> RecipeDef:
	var id := get_recipe_id()
	return Content.get_recipe(id) if id != "" and Content.has_recipe(id) else null


## Recipes an assembler can be set to (by station; unlocks are checked per player on the server).
func allowed_stations() -> PackedStringArray:
	return PackedStringArray(machine_def.params.get("stations", [])) if machine_def else PackedStringArray()


static func can_assemble(stations: PackedStringArray, r: RecipeDef) -> bool:
	return r != null and stations.has(r.station)


func validate_settings(player_key: String, data: Dictionary) -> Dictionary:
	var id := str(data.get(RECIPE_KEY, ""))
	if id == "":
		return {}
	var r := Content.get_recipe(id) if Content.has_recipe(id) else null
	if not can_assemble(allowed_stations(), r):
		return {"error": "The assembler can't make that"}
	if r.requires_blueprint != "" and (world.unlocks == null or not world.unlocks.is_recipe_unlocked(player_key, id)):
		return {"error": "Recipe not unlocked"}
	return {RECIPE_KEY: id}


func _on_settings_changed() -> void:
	progress = 0.0


## Storage crates close enough to draw ingredients from (nearest first).
func get_linked_storage() -> Array[Machine]:
	var out: Array[Machine] = []
	if world == null or world.power == null:
		return out
	var radius := float(machine_def.params.get("storage_radius", 0.0))
	for m: Machine in world.power.get_machines():
		if m is StorageMachine and m.global_position.distance_to(global_position) <= radius:
			out.append(m)
	out.sort_custom(func(a: Machine, b: Machine) -> bool:
		return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return out


func _source_ids() -> PackedStringArray:
	var ids := PackedStringArray([get_input_inventory_id()])
	for m: Machine in get_linked_storage():
		ids.append(m.get_input_inventory_id())
	return ids


func _available(item_id: String) -> int:
	var n := 0
	for id: String in _source_ids():
		var inv := _inv(id)
		if inv != null:
			n += inv.count_of(item_id)
	return n


func _ready_to_craft(r: RecipeDef) -> String:
	for item: Variant in r.inputs:
		if _available(str(item)) < int(r.inputs[item]):
			return "Missing %s" % Machine.item_label(str(item))
	var out := _inv(get_output_inventory_id())
	if out == null or not out.can_add_all(r.outputs):
		return "Output full"
	return ""


func pre_tick(_delta: float) -> void:
	var r := get_recipe()
	_blocked = "Choose a recipe" if r == null else _ready_to_craft(r)
	_wants_power = _blocked == ""


func machine_tick(delta: float) -> void:
	var r := get_recipe()
	if _blocked == "" and powered and r != null:
		progress += delta / maxf(0.01, r.craft_time * machine_def.work_time)
		if progress >= 1.0:
			progress = 0.0
			_craft(r)
	set_status(_work_status(_blocked))
	_auto_transfer(delta)


func _craft(r: RecipeDef) -> void:
	if _ready_to_craft(r) != "":
		return
	for item: Variant in r.inputs:
		var need := int(r.inputs[item])
		for id: String in _source_ids():
			var inv := _inv(id)
			if inv == null or need <= 0:
				continue
			var took := inv.remove(str(item), need)
			if took > 0:
				need -= took
				world.inventory.server_changed(id)
	var out := _inv(get_output_inventory_id())
	for item: Variant in r.outputs:
		out.add(str(item), int(r.outputs[item]))
	world.inventory.server_changed(out.inventory_id)


func is_transfer_source() -> bool:
	return true


func accepts_from(src: Machine, item_id: String) -> String:
	if src == self:
		return ""
	return link_input_for(item_id)


func link_input_for(item_id: String) -> String:
	var r := get_recipe()
	if r == null or not r.inputs.has(item_id):
		return ""
	return super.link_input_for(item_id)
