class_name InventoryScreen
extends UiScreen
## The PDA (Tab / I), with six tabs:
##  - Backpack: the 32-slot backpack (top row = hotbar) and equipment, with a big card for the
##    selected item (picture, what it is, how to use it) and Use / Equip / Drop.
##  - Crafting: the crafting book (CraftingPanel): recipes you know, a page per recipe.
##  - Databank: every item you know about, with what it's made from and used in.
##  - Discoveries: scanner readouts of the landmarks you surveyed (unread count on the tab).
##  - Directives: the escape pod computer's first-steps directives (done, current, locked).

const GRID_COLUMNS := 8
const EQUIP_CAPTIONS: PackedStringArray = ["Tank", "Suit", "Layer", "Module"]
const PDA_SIZE := Vector2(1120, 620)
const TABS: PackedStringArray = ["Backpack", "Crafting", "Databank", "Discoveries", "Directives", "Field guide"]
const TAB_WIDTH := 150.0
const HELP_TEXT := "Click an item to read about it. Click to pick up and click another slot to place; drag and drop works too. Right-click splits a stack, shift-click moves it."

enum Tab { BACKPACK, CRAFTING, DATABANK, DISCOVERIES, DIRECTIVES, GUIDE }

var actions: InventoryActions

var _grid: InventoryGrid
var _equip_grid: InventoryGrid
var _card: ItemCard
var _btn_use: Button
var _btn_equip: Button
var _btn_drop: Button
var _crafting: CraftingPanel
var _databank: DatabankPanel
var _discoveries: DiscoveriesPanel
var _guide := preload("res://ui/components/field_guide.gd").new()
var _directives: DirectivesPanel
var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _tab: int = Tab.BACKPACK


func _init() -> void:
	screen_id = "inventory"
	title = "PDA"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_panel.custom_minimum_size = PDA_SIZE
	actions = InventoryActions.new(world)
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	for i in TABS.size():
		var b := UiStyle.button(TABS[i])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.x = TAB_WIDTH
		b.pressed.connect(func() -> void: show_tab(i))
		tabs.add_child(b)
		_tab_buttons.append(b)
	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(stack)
	var backpack := _build_backpack()
	_crafting = CraftingPanel.new()
	_crafting.setup(world, "hand", 0)
	_crafting.toast.connect(say)
	_databank = DatabankPanel.new()
	_databank.setup(world)
	_discoveries = DiscoveriesPanel.new()
	_discoveries.unread_changed.connect(_on_unread_changed)
	_discoveries.setup(world)
	_directives = DirectivesPanel.new()
	_directives.setup(world)
	_guide.setup(world)
	for page: Control in [backpack, _crafting, _databank, _discoveries, _directives, _guide]:
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		stack.add_child(page)
		_pages.append(page)
	# The stack is a plain Control, so it needs the tallest page's height to lay out.
	stack.custom_minimum_size.y = CraftingPanel.LIST_MIN_HEIGHT + 120.0
	actions.selection_changed.connect(_update_detail)
	if world != null and world.inventory != null:
		world.inventory.inventory_changed.connect(func(_id: String) -> void: _update_detail())
	if world != null and world.unlocks != null:
		world.unlocks.unlocks_changed.connect(func(_k: String) -> void:
			if visible and _tab == Tab.DATABANK:
				_databank.refresh())
	show_tab(Tab.BACKPACK)
	_update_detail()


func _build_backpack() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	var left := VBoxContainer.new()
	row.add_child(left)
	var head := HBoxContainer.new()
	left.add_child(head)
	var lbl := UiStyle.label("Backpack  (top row = hotbar, keys 1-8)", UiStyle.VARIATION_DIM)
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
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override(&"separation", 10)
	detail.add_child(dv)
	_card = ItemCard.new()
	_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(_card)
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
	return row


func show_tab(tab: int) -> void:
	_tab = clampi(tab, 0, _pages.size() - 1)
	for i in _pages.size():
		_pages[i].visible = i == _tab
		_tab_buttons[i].button_pressed = i == _tab
	if _tab == Tab.CRAFTING:
		_crafting.refresh()
	elif _tab == Tab.DATABANK:
		_databank.refresh()
	elif _tab == Tab.DISCOVERIES:
		_discoveries.open()
	elif _tab == Tab.DIRECTIVES:
		_directives.open()
	elif _tab == Tab.GUIDE:
		_guide.open()


func get_tab() -> int:
	return _tab


func get_crafting() -> CraftingPanel:
	return _crafting


func get_databank() -> DatabankPanel:
	return _databank


func get_discoveries() -> DiscoveriesPanel:
	return _discoveries


func get_directives() -> DirectivesPanel:
	return _directives


func get_tab_button(tab: int) -> Button:
	return _tab_buttons[tab]


## "Discoveries (2 new)" while some readouts are unopened.
func _on_unread_changed(count: int) -> void:
	if _tab_buttons.size() > Tab.DISCOVERIES:
		var b := _tab_buttons[Tab.DISCOVERIES]
		b.text = TABS[Tab.DISCOVERIES] + (" (%d new)" % count if count > 0 else "")


func get_card() -> ItemCard:
	return _card


func _on_open(p_data: Dictionary) -> void:
	actions.clear_all()
	_grid.bind_inventory(actions.local_inv_id())
	_equip_grid.bind_inventory(actions.local_equip_id())
	show_tab(int(p_data.get("tab", _tab)))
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
		_card.show_empty("Select an item", HELP_TEXT)
		_btn_use.visible = false
		_btn_equip.visible = false
		_btn_drop.visible = false
		return
	var item_id := str(stack["id"])
	var def := Content.get_item(item_id) if Content.has_item(item_id) else null
	_card.show_item(item_id, int(stack["count"]))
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
