class_name Machine
extends StaticBody3D
## Base class for machine piece roots (generators, extractors, smelters, storage, fabricator).
## OWNER: agent E. Implements the BuildService entity contract. STUB: flesh out.
##
## Replicate status for UIs with a MultiplayerSynchronizer (server authority) on `powered`,
## `progress`, `status_text`. Inventories live in InventoryService under
## "machine:<entity_id>:in" / "machine:<entity_id>:out" (storage uses "container:<entity_id>").

var world: World
var entity_id: int = 0
var machine_def: MachineDef
var powered: bool = false
var progress: float = 0.0
var status_text: String = ""


func on_placed(p_world: World, p_entity_id: int) -> void:
	world = p_world
	entity_id = p_entity_id
	var piece := Content.get_build_piece(str(get_meta("piece_id", "")))
	if piece:
		machine_def = Content.get_machine(piece.machine_id)
	world.power.register_machine(self)


func on_removed() -> void:
	if world:
		world.power.unregister_machine(self)


func serialize_entity() -> Dictionary:
	return {"progress": progress}


func deserialize_entity(data: Dictionary) -> void:
	progress = float(data.get("progress", 0.0))


## Server: advance simulation. Called by PowerService every tick.
func machine_tick(_delta: float) -> void:
	pass


func get_input_inventory_id() -> String:
	return "machine:%d:in" % entity_id


func get_output_inventory_id() -> String:
	return "machine:%d:out" % entity_id
