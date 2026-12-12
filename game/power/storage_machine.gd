class_name StorageMachine
extends Machine
## Storage crate: a container inventory ("container:<entity_id>"). Accepts anything pushed to it.


func get_input_inventory_id() -> String:
	return InventoryService.container_inv_id(entity_id)


func get_output_inventory_id() -> String:
	return get_input_inventory_id()


func get_inventory_ids() -> PackedStringArray:
	return PackedStringArray([get_input_inventory_id()])


func _create_inventories() -> void:
	world.inventory.server_create_inventory(get_input_inventory_id(), machine_def.output_slots)


func machine_tick(_delta: float) -> void:
	var inv := _inv(get_input_inventory_id())
	if inv == null:
		return
	var used := 0
	for s: Dictionary in inv.slots:
		if not s.is_empty():
			used += 1
	set_status("%d/%d slots" % [used, inv.size()])


func accepts_from(_src: Machine, item_id: String) -> String:
	var inv := _inv(get_input_inventory_id())
	return get_input_inventory_id() if inv != null and inv.space_for(item_id) > 0 else ""


func _on_interacted(_player: Player) -> void:
	if world == null or machine_def == null:
		return
	world.inventory.request_open(get_input_inventory_id())
	world.request_ui("container", {"inventory_id": get_input_inventory_id(), "title": machine_def.display_name})


func link_input_for(item_id: String) -> String:
	return accepts_from(null, item_id)


func link_output_id() -> String:
	return get_input_inventory_id()
