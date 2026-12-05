class_name InventoryScreen
extends UiScreen
## Inventory (Tab / I): 32-slot backpack with the hotbar row highlighted, equipment slots, an item
## detail panel (use / equip / drop) and the hand-crafting panel.

const GRID_COLUMNS := 8
const EQUIP_CAPTIONS: PackedStringArray = ["Tank", "Suit"]

var actions: InventoryActions

var _grid: InventoryGrid
var _equip_grid: InventoryGrid
var _detail_name: Label
var _detail_desc: Label
var _btn_use: Button
var _btn_equip: Button
var _btn_drop: Button
var _crafting: CraftingPanel


func _init() -> void:
	screen_id = "inventory"
	title = "Inventory"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	actions = InventoryActions.new(world)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	var left := VBoxContainer.new()
	row.add_child(left)
	var head := HBoxContainer.new()
	left.add_child(head)
	var lbl := UiStyle.label("Backpack  (top row = hotbar)", UiStyle.VARIATION_DIM)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(lbl)
	var sort := UiStyle.button("Sort")
	sort.tooltip_text = "Merge stacks and group items by kind (the hotbar stays as it is)"
	sort.focus_mode = Control.FOCUS_NONE
	sort.pressed.connect(func() -> void:
		if world != null and world.inventory != null:
			world.inventory.request_sort(actions.local_inv_id()))
	head.add_child(sort)
	_grid = InventoryGrid.new()
	left.add_child(_grid)
	_grid.setup(world, actions, actions.local_inv_id(), GRID_COLUMNS, InventoryActions.HOTBAR_COUNT)
	left.add_child(UiStyle.label("Equipment", UiStyle.VARIATION_DIM))
	_equip_grid = InventoryGrid.new()
	left.add_child(_equip_grid)
	_equip_grid.setup(world, actions, actions.local_equip_id(), GRID_COLUMNS, 0, EQUIP_CAPTIONS)
	var detail := PanelContainer.new()
	detail.theme_type_variation = &"InnerPanel"
	left.add_child(detail)
	var dv := VBoxContainer.new()
	detail.add_child(dv)
	_detail_name = UiStyle.label("Select an item")
	dv.add_child(_detail_name)
	_detail_desc = UiStyle.label("", UiStyle.VARIATION_DIM)
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc.custom_minimum_size.x = 420
	dv.add_child(_detail_desc)
	var buttons := HBoxContainer.new()
	dv.add_child(buttons)
	_btn_use = UiStyle.button("Use", &"AccentButton")
	_btn_use.pressed.connect(_on_use)
	buttons.add_child(_btn_use)
	_btn_equip = UiStyle.button("Equip")
	_btn_equip.pressed.connect(_on_equip)
	buttons.add_child(_btn_equip)
	_btn_drop = UiStyle.button("Drop", &"DangerButton")
	_btn_drop.pressed.connect(_on_drop)
	buttons.add_child(_btn_drop)
	for b: Button in [_btn_use, _btn_equip, _btn_drop]:
		b.focus_mode = Control.FOCUS_NONE
	row.add_child(VSeparator.new())
	_crafting = CraftingPanel.new()
	row.add_child(_crafting)
	_crafting.setup(world, "hand", 0)
	_crafting.toast.connect(say)
	actions.selection_changed.connect(_update_detail)
	if world != null and world.inventory != null:
		world.inventory.inventory_changed.connect(func(_id: String) -> void: _update_detail())
	_update_detail()


func _on_open(_p_data: Dictionary) -> void:
	actions.clear_all()
	_grid.bind_inventory(actions.local_inv_id())
	_equip_grid.bind_inventory(actions.local_equip_id())
	_crafting.refresh()
	_update_detail()


func _on_close() -> void:
	actions.clear_all()


func _selected_slot() -> int:
	if actions.selected.is_empty() or actions.selected["inv"] != actions.local_inv_id():
		return -1
	return int(actions.selected["slot"])


func _update_detail() -> void:
	var sel := actions.selected
	var stack: Dictionary = {} if sel.is_empty() else actions.stack_at(str(sel["inv"]), int(sel["slot"]))
	if stack.is_empty():
		_detail_name.text = "Select an item"
		_detail_desc.text = "Click to pick up, click another slot to place. Drag and drop, right-click to split, shift-click to quick move."
		_btn_use.visible = false
		_btn_equip.visible = false
		_btn_drop.visible = false
		return
	var item_id := str(stack["id"])
	var def := Content.get_item(item_id) if Content.has_item(item_id) else null
	_detail_name.text = "%s  x%d" % [Content.item_name(item_id), int(stack["count"])]
	_detail_desc.text = def.description if def != null else ""
	var mine := _selected_slot() >= 0
	_btn_use.visible = mine and def != null and def.is_consumable()
	_btn_equip.visible = mine and def != null and def.equip_slot != "" and actions.can_equip()
	_btn_drop.visible = mine and actions.can_drop()


func _on_use() -> void:
	var s := _selected_slot()
	if s >= 0:
		actions.consume(s)


func _on_equip() -> void:
	var s := _selected_slot()
	if s >= 0:
		actions.equip(s)


func _on_drop() -> void:
	var s := _selected_slot()
	if s >= 0:
		actions.drop(s)
