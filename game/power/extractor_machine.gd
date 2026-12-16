class_name ExtractorMachine
extends Machine
## Auto-extractor: while powered produces one item per work_time from the nearest ore node.
## A MachineDef with `item_id` set (water condenser, hydroponic bed) always produces that item instead.

## An explicit resource (tests / saves) disables scanning.
var resource_locked: bool = false
var _rescan_timer: float = 0.0


func set_resource_item(item_id: String) -> void:
	resource_item = item_id
	resource_locked = item_id != ""


func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["resource_item"] = resource_item
	d["resource_locked"] = resource_locked
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	resource_item = str(data.get("resource_item", ""))
	resource_locked = bool(data.get("resource_locked", resource_item != ""))


func is_transfer_source() -> bool:
	return true


func rescan_after_move() -> void:
	if not resource_locked and machine_def != null and machine_def.item_id.is_empty():
		_rescan_timer = 0.0
		var next := _scan_resource()
		if next != resource_item:
			progress = 0.0
		resource_item = next


func _scan_resource() -> String:
	var radius := float(machine_def.params.get("search_radius", 0.0))
	var best := ""
	var best_d := radius * radius
	var g := world.gathering
	for id: int in g.get_node_ids():
		var def := g.get_node_def(id)
		if def == null or def.placement != "ore" or def.drops.is_empty() or not g.is_node_alive(id):
			continue
		var d := g.get_node_position(id).distance_squared_to(global_position)
		if d <= best_d:
			best_d = d
			best = str(def.drops.keys()[0])
	return best


func _has_space() -> bool:
	var out := _inv(get_output_inventory_id())
	return out != null and resource_item != "" and out.space_for(resource_item) > 0


func pre_tick(delta: float) -> void:
	if machine_def != null and machine_def.item_id != "":
		resource_item = machine_def.item_id
	elif not resource_locked:
		_rescan_timer += delta
		if resource_item == "" or _rescan_timer >= world.power.config.rescan_interval:
			_rescan_timer = 0.0
			resource_item = _scan_resource()
	_wants_power = _has_space()


func machine_tick(delta: float) -> void:
	var blocked := ""
	if resource_item == "":
		blocked = "No ore in range"
	elif not _has_space():
		blocked = "Output full"
	if blocked == "":
		if powered:
			progress += delta / maxf(0.01, machine_def.work_time)
			if progress >= 1.0:
				progress = 0.0
				var out := _inv(get_output_inventory_id())
				out.add(resource_item, 1)
				world.inventory.server_changed(out.inventory_id)
	set_status(_work_status(blocked))
	_auto_transfer(delta)
