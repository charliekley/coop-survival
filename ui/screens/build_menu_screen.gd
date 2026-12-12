class_name BuildMenuScreen
extends UiScreen
## Build menu (B): pieces grouped by `build_category`, locked ones greyed with the blueprint hint.
## Picking an unlocked piece closes the menu and starts placement mode.

const CARD_WIDTH := 226.0
const LIST_HEIGHT := 500.0
## Build menu sections in this order (any other category follows, alphabetically) and their headings.
const CATEGORY_ORDER: Array[String] = [
	"structure", "storage", "power", "processing", "life_support", "automation", "utility", "machine",
]
const CATEGORY_TITLES: Dictionary = {
	"structure": "Structure", "storage": "Storage", "power": "Power", "processing": "Processing",
	"life_support": "Life support", "automation": "Automation", "utility": "Utility", "machine": "Other machines",
}

var _list: VBoxContainer


func _init() -> void:
	screen_id = "build_menu"
	title = "Build"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var scroll := make_scroll(LIST_HEIGHT)
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)


func _on_open(_p_data: Dictionary) -> void:
	refresh()


func refresh() -> void:
	UiStyle.clear_children(_list)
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
		_list.add_child(UiStyle.label(str(CATEGORY_TITLES.get(cat, cat.capitalize())), UiStyle.VARIATION_HEADER))
		var flow := HFlowContainer.new()
		_list.add_child(flow)
		var defs: Array = groups[cat]
		defs.sort_custom(func(a: BuildPieceDef, b: BuildPieceDef) -> bool: return a.display_name < b.display_name)
		for def: BuildPieceDef in defs:
			flow.add_child(_make_card(def, inv))
	if cats.is_empty():
		_list.add_child(UiStyle.label("No building pieces available.", UiStyle.VARIATION_DIM))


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


func _make_card(def: BuildPieceDef, inv: Inventory) -> Control:
	var unlocked := _is_unlocked(def)
	var card := PanelContainer.new()
	card.theme_type_variation = &"InnerPanel"
	card.custom_minimum_size.x = CARD_WIDTH
	card.tooltip_text = def.description
	if not unlocked:
		card.modulate = Color(1, 1, 1, 0.55)
	var v := VBoxContainer.new()
	card.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = Vector2(36, 36)
	icon.set_generated(UiStyle.COLOR_TEAL if unlocked else UiStyle.COLOR_DIM, ItemIcons.initials_of(def.display_name if def.display_name != "" else def.id))
	head.add_child(icon)
	head.add_child(UiStyle.label(def.display_name if def.display_name != "" else def.id))
	var cost_row := HFlowContainer.new()
	v.add_child(cost_row)
	var affordable := true
	for k: Variant in def.cost:
		var need := int(def.cost[k])
		var have := inv.count_of(str(k)) if inv != null else 0
		affordable = affordable and have >= need
		cost_row.add_child(UiStyle.label("%s %d/%d" % [UiStyle.item_name(str(k)), have, need], UiStyle.VARIATION_GOOD if have >= need else UiStyle.VARIATION_BAD))
	if not unlocked:
		var hint := UiStyle.label("Locked: " + unlock_hint(def), UiStyle.VARIATION_WARN)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(hint)
	# Unaffordable pieces stay pickable (placing shows what's missing) but don't look ready.
	var btn := UiStyle.button("Build" if unlocked else "Locked", &"AccentButton" if affordable else &"")
	btn.name = "BuildButton"
	btn.disabled = not unlocked
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = def.description
	btn.pressed.connect(func() -> void: _pick(def.id))
	v.add_child(btn)
	return card


func _pick(piece_id: String) -> void:
	close_requested.emit()
	if world != null and world.building != null:
		world.building.begin_placement(piece_id)
