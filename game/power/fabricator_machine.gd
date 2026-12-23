class_name FabricatorMachine
extends Machine
## Fabricator / pod workbench: no simulation, just the crafting station (CraftingService handles recipes).
## Shows the hologram print of what it is making (FabricationPrint) on its print bed.

## Where the print stands, relative to the station.
@export var damaged_display := false
@export var print_bed_offset: Vector3 = Vector3(0.0, 1.03, 0.0)


func _ready() -> void:
	super._ready()
	if damaged_display and DisplayServer.get_name() != "headless":
		InstrumentPanel.new().damaged_display(self)
	var bed := FabricationPrint.new()
	bed.name = "PrintBed"
	bed.position = print_bed_offset
	add_child(bed)


func machine_tick(_delta: float) -> void:
	set_status("Precision head offline" if machine_def != null and machine_def.station == CraftingService.POD_STATION else "Ready")


func _on_interacted(_player: Player) -> void:
	if world == null or machine_def == null:
		return
	world.request_ui("crafting", {"station": machine_def.station, "entity_id": entity_id})
