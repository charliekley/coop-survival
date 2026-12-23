class_name DatabankPanel
extends HBoxContainer
## PDA databank: every item you know about (from known recipes or your backpack), by section, with a
## picture, what it is, how to use it, and which of your known recipes make or use it. Items you
## haven't come across are not listed.

const INDEX_WIDTH := 290.0
const LIST_MIN_HEIGHT := 300.0
const TILE_ICON := Vector2(36, 36)
const MAX_LINKS := 6

var _world: World
var _list: VBoxContainer
var _card: ItemCard
var _made_from: Label
var _used_in: Label
var _selected_id: String = ""
var _tiles: Dictionary = {}  # item id -> Button


func setup(world: World) -> void:
	_world = world
	if _list == null:
		_build()
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 12)
	var index := VBoxContainer.new()
	index.custom_minimum_size.x = INDEX_WIDTH
	add_child(index)
	index.add_child(UiStyle.label("Databank", UiStyle.VARIATION_HEADER))
	var scroll := UiScreen.make_scroll(LIST_MIN_HEIGHT)
	index.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	var page := PanelContainer.new()
	page.theme_type_variation = &"InnerPanel"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(page)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override(&"separation", 8)
	page.add_child(pv)
	_card = ItemCard.new()
	pv.add_child(_card)
	_made_from = UiStyle.label("", UiStyle.VARIATION_DIM)
	_made_from.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_made_from.custom_minimum_size.x = ItemCard.TEXT_WIDTH
	pv.add_child(_made_from)
	_used_in = UiStyle.label("", UiStyle.VARIATION_DIM)
	_used_in.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_used_in.custom_minimum_size.x = ItemCard.TEXT_WIDTH
	pv.add_child(_used_in)


func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_tiles.clear()
	var ids := get_known_items()
	for group: Array in PdaCatalog.group_by_category(ids, func(e: Variant) -> int: return PdaCatalog.item_category(str(e))):
		_list.add_child(UiStyle.label(PdaCatalog.category_name(int(group[0])), UiStyle.VARIATION_DIM))
		for id: Variant in group[1]:
			_list.add_child(_make_tile(str(id)))
	if not ids.has(_selected_id):
		_selected_id = ids[0] if not ids.is_empty() else ""
	select_item(_selected_id)


func get_known_items() -> Array[String]:
	return PdaCatalog.known_items(_world, _world.local_player_key() if _world != null else "")


func get_selected_item_id() -> String:
	return _selected_id


func select_item(item_id: String) -> void:
	_selected_id = item_id
	for id: String in _tiles:
		(_tiles[id] as Button).button_pressed = id == item_id
	if item_id == "":
		_card.show_empty("Nothing catalogued yet.")
		_made_from.text = ""
		_used_in.text = ""
		return
	_card.show_item(item_id)
	var key := _world.local_player_key() if _world != null else ""
	_made_from.text = _links("Made from", PdaCatalog.recipes_making(_world, key, item_id), true)
	_used_in.text = _links("Used in", PdaCatalog.recipes_using(_world, key, item_id), false)
	if _world != null and _world.unlocks.is_blueprint_unlocked(key,"bp_power"):
		var bench_uses := PackedStringArray()
		for job: String in ModBench.JOBS:
			var spec: Array = ModBench.JOBS[job]
			if job.begins_with("un"):
				continue
			if spec[2].has(item_id) and job != "strip":
				_made_from.text = "Modification Bench   /   " + UiStyle.format_items(spec[1])
			if spec[1].has(item_id):
				bench_uses.append(spec[0])
		if not bench_uses.is_empty():
			_used_in.text += ("\n" if _used_in.text != "" else "") + "Bench   /   " + ", ".join(bench_uses)
	_made_from.visible = _made_from.text != ""
	_used_in.visible = _used_in.text != ""


## "Made from: 2 Plant Fiber + 1 Resin (By hand)" / "Used in: Rope, Medkit".
func _links(caption: String, recipes: Array[RecipeDef], show_inputs: bool) -> String:
	if recipes.is_empty():
		return ""
	var parts: PackedStringArray = []
	for r: RecipeDef in recipes.slice(0, MAX_LINKS):
		if show_inputs:
			parts.append("%s (%s)" % [UiStyle.format_items(r.inputs), PdaCatalog.station_name(r.station)])
		else:
			parts.append(PdaCatalog.recipe_title(r))
	return "%s: %s" % [caption, ", ".join(parts)]


func _make_tile(item_id: String) -> Control:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = TILE_ICON.y + 8
	b.pressed.connect(func() -> void: select_item(item_id))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = TILE_ICON
	icon.set_item(item_id)
	row.add_child(icon)
	var title_lbl := UiStyle.label(Content.item_name(item_id))
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title_lbl)
	_tiles[item_id] = b
	return b
