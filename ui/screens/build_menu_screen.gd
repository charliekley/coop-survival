class_name BuildMenuScreen
extends UiScreen
## Build menu (B): pieces grouped by `build_category`, locked ones greyed with the blueprint hint.
## Picking an unlocked piece closes the menu and starts placement mode.

const PORTRAITS := preload("res://ui/components/build_portraits.gd")
const SHEET := preload("res://assets/icons/structures.png")
const CARD_WIDTH := 164.0
## Build menu sections in this order (any other category follows, alphabetically) and their headings.
const CATEGORY_ORDER: Array[String] = [
	"structure", "angled", "interior", "storage", "power", "processing", "life_support", "automation", "vehicles", "utility", "decor", "machine",
]
const CATEGORY_TITLES: Dictionary = {
	"structure": "Structure", "angled": "Angled", "interior": "Interior", "storage": "Storage", "power": "Power", "processing": "Processing",
	"life_support": "Life support", "automation": "Automation", "vehicles": "Vehicles", "utility": "Utility", "decor": "Decor", "machine": "Machines",
}

var _list: VBoxContainer
var _tabs: HFlowContainer
var _detail: VBoxContainer
var _chosen := ""
var _cards: Dictionary = {}
var _category := "structure"
var _groups: Dictionary = {}


func _init() -> void:
	screen_id = "build_menu"
	title = "Construction"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_tabs = HFlowContainer.new()
	body.add_child(_tabs)
	_panel.custom_minimum_size = InventoryScreen.PDA_SIZE
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	_list = VBoxContainer.new()
	_list.custom_minimum_size.x = 682
	var scroll := make_scroll()
	scroll.custom_minimum_size.x = 696
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	row.add_child(scroll)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override(&"separation", 7)
	panel.add_child(_detail)


func _on_open(_p_data: Dictionary) -> void:
	refresh()


func refresh() -> void:
	UiStyle.clear_children(_list)
	UiStyle.clear_children(_tabs)
	_groups.clear()
	_cards.clear()
	var groups: Dictionary = {}
	for id: String in Content.build_pieces:
		var def: BuildPieceDef = Content.build_pieces[id]
		if not def.buildable:
			continue
		if not groups.has(def.build_category):
			groups[def.build_category] = []
		(groups[def.build_category] as Array).append(def)
	var cats: Array = groups.keys()
	cats.sort_custom(category_before)
	var inv := world.inventory.get_local_inventory() if world != null and world.inventory != null else null
	for cat: String in cats:
		var tab := UiStyle.button(str(CATEGORY_TITLES.get(cat, cat.capitalize())))
		tab.pressed.connect(_select.bind(cat))
		_tabs.add_child(tab)
		var flow := GridContainer.new()
		flow.columns = 4
		flow.add_theme_constant_override(&"h_separation", 8)
		flow.add_theme_constant_override(&"v_separation", 8)
		_list.add_child(flow)
		_groups[cat] = [tab, flow]
		var defs: Array = groups[cat]
		defs.sort_custom(func(a: BuildPieceDef, b: BuildPieceDef) -> bool: return a.display_name < b.display_name)
		for def: BuildPieceDef in defs:
			flow.add_child(_make_card(def, inv))
	_select(_category)
	if cats.is_empty():
		_list.add_child(UiStyle.label("No building pieces available.", UiStyle.VARIATION_DIM))


func _select(cat: String) -> void:
	_category = cat
	for key: String in _groups:
		var pair: Array = _groups[key]
		(pair[0] as Button).theme_type_variation = &"AccentButton" if key == cat else &""
		(pair[1] as Control).visible = key == cat
	if not _groups.has(cat):
		return
	var grid := _groups[cat][1] as GridContainer
	if not _cards.has(_chosen) or Content.get_build_piece(_chosen).build_category != cat:
		_chosen = str(grid.get_child(0).get_meta("id"))
		for child: Node in grid.get_children():
			if child.get_meta("ready"):
				_chosen = str(child.get_meta("id"))
				break
	_inspect(_chosen)


## Sort order of build menu sections: CATEGORY_ORDER first, then unknown ones alphabetically.
static func category_before(a: String, b: String) -> bool:
	var ia := CATEGORY_ORDER.find(a)
	var ib := CATEGORY_ORDER.find(b)
	if ia < 0:
		ia = CATEGORY_ORDER.size()
	if ib < 0:
		ib = CATEGORY_ORDER.size()
	return ia < ib or (ia == ib and a < b)


## The blueprint hint explaining how to unlock a piece ("" if none known).
static func unlock_hint(def: BuildPieceDef) -> String:
	var bp_id := def.requires_blueprint
	if bp_id == "":
		for id: String in Content.blueprints:
			var bp: BlueprintDef = Content.blueprints[id]
			if bp.unlocks_build_pieces.has(def.id):
				bp_id = id
				break
	var bp := Content.get_blueprint(bp_id) if bp_id != "" else null
	return bp.hint if bp != null and bp.hint != "" else "Not yet unlocked"


func _is_unlocked(def: BuildPieceDef) -> bool:
	if world == null or world.unlocks == null:
		return def.requires_blueprint == ""
	return world.unlocks.is_build_piece_unlocked(get_local_key(), def.id)


static func portrait(id: String, height: float) -> TextureRect:
	var image := TextureRect.new()
	image.custom_minimum_size.y = height
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var index := int(PORTRAITS.CELLS.get(id, -1))
	if index >= 0:
		var region := AtlasTexture.new()
		region.atlas = SHEET
		region.region = Rect2(index % 6 * 256, index / 6 * 256, 256, 256)
		region.filter_clip = true
		image.texture = region
	return image


func _make_card(def: BuildPieceDef, inv: Inventory) -> Control:
	var open := _is_unlocked(def)
	var stocked := open and inv != null and inv.has_items(def.cost)
	var ready := stocked and _has_builder(inv)
	var card := PanelContainer.new()
	card.set_meta("id", def.id)
	card.set_meta("ready", ready)
	card.theme_type_variation = &"InnerPanel"
	card.tooltip_text = def.description
	card.custom_minimum_size = Vector2(CARD_WIDTH, 194)
	var b := Button.new()
	b.toggle_mode = true
	b.tooltip_text = def.description
	b.pressed.connect(_inspect.bind(def.id))
	card.add_child(b)
	_cards[def.id] = b
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(stack)
	stack.add_child(portrait(def.id, 106))
	var label := UiStyle.label(def.display_name, UiStyle.VARIATION_SMALL)
	if def.display_name.length() > 14:
		label.add_theme_font_size_override(&"font_size", 13)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(label)
	var missing := 0
	if open and not stocked:
		for item: String in def.cost:
			missing += maxi(0, int(def.cost[item]) - (inv.count_of(item) if inv != null else 0))
	var tag := UiStyle.label("Ready" if ready else ("Needs builder" if stocked else ("%d short" % missing if open else "Locked")), UiStyle.VARIATION_SMALL)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.modulate = UiStyle.COLOR_GREEN if ready else (UiStyle.COLOR_AMBER if open else UiStyle.COLOR_DIM)
	stack.add_child(tag)
	if not open:
		stack.modulate = Color(0.72, 0.8, 0.85)
	return card


## The builder tool must be carried to place anything, so a piece without it is not ready yet.
func _has_builder(inv: Inventory) -> bool:
	var config := BuildConfig.load_default()
	return not config.require_build_tool or (inv != null and inv.count_of(config.build_tool_item) > 0)


func _inspect(id: String) -> void:
	_chosen = id
	for key: String in _cards:
		(_cards[key] as Button).button_pressed = key == id
	UiStyle.clear_children(_detail)
	var def := Content.get_build_piece(id)
	var inv := world.inventory.get_local_inventory() if world != null else null
	var open := _is_unlocked(def)
	var ready := open and inv != null and inv.has_items(def.cost) and _has_builder(inv)
	_detail.add_child(portrait(id, 150))
	_detail.add_child(UiStyle.label(def.display_name, UiStyle.VARIATION_HEADER))
	var desc := UiStyle.label(def.description, UiStyle.VARIATION_SMALL)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(desc)
	for k: String in def.cost:
		var have := inv.count_of(k) if inv != null else 0
		var row := HBoxContainer.new()
		_detail.add_child(row)
		var icon := ItemIconView.new()
		icon.custom_minimum_size = Vector2(28, 28)
		icon.set_item(k)
		row.add_child(icon)
		row.add_child(UiStyle.label(Content.item_name(k)))
		row.add_child(UiStyle.spacer())
		row.add_child(UiStyle.label("%d / %d" % [have, def.cost[k]], UiStyle.VARIATION_GOOD if have >= int(def.cost[k]) else UiStyle.VARIATION_WARN))
	_detail.add_child(UiStyle.spacer())
	if not open:
		var hint := UiStyle.label(unlock_hint(def), UiStyle.VARIATION_WARN)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(hint)
	if open and not _has_builder(inv):
		_detail.add_child(UiStyle.label("Craft a %s first" % Content.item_name(BuildConfig.load_default().build_tool_item),
			UiStyle.VARIATION_WARN))
	var btn := UiStyle.button("Place " + def.display_name if ready else ("Preview placement" if open else "Blueprint required"), &"AccentButton" if ready else &"")
	btn.name = "BuildButton"
	btn.disabled = not open
	btn.pressed.connect(_pick.bind(id))
	_detail.add_child(btn)


func _pick(piece_id: String) -> void:
	close_requested.emit()
	if world != null and world.building != null:
		world.building.begin_placement(piece_id)
