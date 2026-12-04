class_name CraftingScreen
extends UiScreen
## Station crafting (opened via `ui_requested("crafting", {"station", "entity_id"})`).

var _panel_crafting: CraftingPanel


func _init() -> void:
	screen_id = "crafting"
	title = "Crafting"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_panel_crafting = CraftingPanel.new()
	body.add_child(_panel_crafting)
	_panel_crafting.setup(world, "hand", 0)
	_panel_crafting.toast.connect(say)


func _on_open(p_data: Dictionary) -> void:
	_panel_crafting.set_station(str(p_data.get("station", "hand")), int(p_data.get("entity_id", 0)))


func _get_title() -> String:
	var station := str(data.get("station", "hand"))
	return "Crafting" if station == "hand" else station.capitalize()
