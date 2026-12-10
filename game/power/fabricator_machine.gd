class_name FabricatorMachine
extends Machine
## Fabricator: no simulation, just the crafting station (CraftingService handles recipes).


func machine_tick(_delta: float) -> void:
	set_status("Ready")


func _on_interacted(_player: Player) -> void:
	if world == null or machine_def == null:
		return
	world.request_ui("crafting", {"station": machine_def.station, "entity_id": entity_id})
