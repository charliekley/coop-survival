class_name BiomassMachine
extends Machine
## Biomass generator: burns fuel items from its input buffer (MachineDef.params.fuels: item -> seconds).


func get_fuels() -> Dictionary:
	return machine_def.params.get("fuels", {}) if machine_def else {}


func get_power_output() -> float:
	return machine_def.power if machine_def and fuel_left > 0.0 else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return output_now > 0.0


func pre_tick(_delta: float) -> void:
	if fuel_left > 0.0:
		return
	var inv := _inv(get_input_inventory_id())
	if inv == null:
		return
	var fuels := get_fuels()
	for item: Variant in fuels:
		if inv.remove(str(item), 1) == 1:
			fuel_left = float(fuels[item])
			world.inventory.server_changed(inv.inventory_id)
			return


func machine_tick(delta: float) -> void:
	if fuel_left > 0.0:
		fuel_left = maxf(0.0, fuel_left - delta)
		set_status("Burning (%ds)" % ceili(fuel_left))
	else:
		set_status("No fuel")


func accepts_from(_src: Machine, item_id: String) -> String:
	if not get_fuels().has(item_id):
		return ""
	var inv := _inv(get_input_inventory_id())
	return get_input_inventory_id() if inv != null and inv.space_for(item_id) > 0 else ""


func link_input_for(item_id: String) -> String:
	return accepts_from(null, item_id)
