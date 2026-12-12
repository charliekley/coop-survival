class_name CraftingPanel
extends HBoxContainer
## Crafting book (PDA). Left: an index of the recipes you know, by section: standard recipes plus
## those your blueprints unlocked; locked ones stay hidden and are only counted. Right: the open
## recipe's page with a big picture, what it is, its ingredients (have / need) and where it's made.
## In the backpack ("hand") it lists every known recipe and crafts the hand ones; at a station it
## lists that station's recipes, and "have" also counts the storage crates around it.

signal toast(text: String)

const LIST_MIN_HEIGHT := 300.0
const INDEX_WIDTH := 290.0
const PAGE_WIDTH := 470.0
const TILE_ICON := Vector2(36, 36)
const PAGE_ICON := Vector2(96, 96)
const INGREDIENT_ICON := Vector2(44, 44)
const DISCOVER_HINT := "%d more recipe%s to discover. Scan wreckage and alien tech to unlock blueprints."

## "Craft x5" button and shift-click queue up to this many.
const BULK_COUNT := 5
## How often (s) an open station panel re-asks the server for the nearby crate totals.
const STOCK_REFRESH_S := 1.0
const QUEUE_BAR_HEIGHT := 10.0
const MSEC_PER_S := 1000.0

var station: String = "hand"
var station_entity_id: int = 0

var _world: World
var _list: VBoxContainer
var _page: VBoxContainer
var _dirty: bool = false
var _title: Label
var _footer: Label
var _queue_label: Label
var _queue_bar: ProgressBar
var _seen_remaining: float = -1.0
var _seen_msec: int = 0
var _stock_accum: float = 0.0
var _selected_id: String = ""
var _tiles: Dictionary = {}  # recipe id -> Button


func setup(world: World, p_station: String = "hand", entity_id: int = 0) -> void:
	_world = world
	station = p_station
	station_entity_id = entity_id
	if _list == null:
		_build()
	_connect_signals()
	_request_stock()
	refresh()


func set_station(p_station: String, entity_id: int) -> void:
	station = p_station
	station_entity_id = entity_id
	_request_stock()
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 12)
	var index := VBoxContainer.new()
	index.custom_minimum_size.x = INDEX_WIDTH
	add_child(index)
	_title = UiStyle.label("Crafting", UiStyle.VARIATION_HEADER)
	index.add_child(_title)
	var scroll := UiScreen.make_scroll(LIST_MIN_HEIGHT)
	index.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_footer = UiStyle.label("", UiStyle.VARIATION_DIM)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer.custom_minimum_size.x = INDEX_WIDTH
	index.add_child(_footer)
	_queue_label = UiStyle.label("", UiStyle.VARIATION_DIM)
	_queue_label.visible = false
	index.add_child(_queue_label)
	_queue_bar = ProgressBar.new()
	_queue_bar.max_value = 1.0
	_queue_bar.show_percentage = false
	_queue_bar.custom_minimum_size.y = QUEUE_BAR_HEIGHT
	_queue_bar.visible = false
	index.add_child(_queue_bar)
	var page_panel := PanelContainer.new()
	page_panel.theme_type_variation = &"InnerPanel"
	page_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_panel.custom_minimum_size.x = PAGE_WIDTH
	add_child(page_panel)
	_page = VBoxContainer.new()
	_page.add_theme_constant_override(&"separation", 8)
	page_panel.add_child(_page)


func _connect_signals() -> void:
	if _world == null:
		return
	_try_connect(_world.inventory, &"inventory_changed")
	_try_connect(_world.unlocks, &"unlocks_changed")
	_try_connect(_world.crafting, &"craft_finished")
	_try_connect(_world.crafting, &"craft_failed")
	_try_connect(_world.crafting, &"station_stock_received")


func _try_connect(obj: Object, sig: StringName) -> void:
	if obj != null and obj.has_signal(sig) and not obj.is_connected(sig, _on_changed):
		obj.connect(sig, _on_changed)


# Signals have varying arities; a vararg-free handler per arity keeps this simple.
func _on_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if not _dirty:
		_dirty = true
		_flush.call_deferred()


func _process(delta: float) -> void:
	_update_queue_bar()
	if station_entity_id <= 0 or not is_visible_in_tree():
		return
	_stock_accum += delta
	if _stock_accum >= STOCK_REFRESH_S:
		_stock_accum = 0.0
		_request_stock()


## Progress of the local player's craft queue: the job being made, how many wait behind it.
func _update_queue_bar() -> void:
	if _queue_bar == null or _world == null or _world.crafting == null or not is_visible_in_tree():
		return
	var jobs: Array = _world.crafting.get_queue(_world.session.local_player_key())
	_queue_bar.visible = not jobs.is_empty()
	_queue_label.visible = _queue_bar.visible
	if jobs.is_empty():
		return
	var job: Dictionary = jobs[0]
	var r := Content.get_recipe(str(job["recipe"]))
	var dur := float(job["duration"])
	var station_id := int(job.get("station_entity", 0))
	var p := _world.crafting.get_print_progress(station_id) if station_id > 0 else -1.0
	if p < 0.0:
		# Hand crafts: the client mirror only changes when the queue does, so run the clock locally.
		var rem := float(job["remaining"])
		if not is_equal_approx(rem, _seen_remaining):
			_seen_remaining = rem
			_seen_msec = Time.get_ticks_msec()
		var left := maxf(0.0, rem - float(Time.get_ticks_msec() - _seen_msec) / MSEC_PER_S)
		p = 1.0 if dur <= 0.0 else 1.0 - left / dur
	_queue_bar.value = clampf(p, 0.0, 1.0)
	var behind := jobs.size() - 1
	_queue_label.text = "%s %s  %d%%%s" % ["Printing" if station_id > 0 else "Making",
		PdaCatalog.recipe_title(r) if r != null else "", int(p * 100.0), ("  (+%d queued)" % behind) if behind > 0 else ""]


func _request_stock() -> void:
	if station_entity_id > 0 and _world != null and _world.crafting != null:
		_world.crafting.request_station_stock(station_entity_id)


## Backpack count plus (at a station) the storage crates around it.
func have_count(item_id: String) -> int:
	if _world == null:
		return 0
	var inv := _world.inventory.get_local_inventory() if _world.inventory != null else null
	var n := inv.count_of(item_id) if inv != null else 0
	if _world.crafting != null:
		n += _world.crafting.get_station_stock(station_entity_id, item_id)
	return n


func _flush() -> void:
	_dirty = false
	if is_inside_tree():
		refresh()


func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_tiles.clear()
	_title.text = "Crafting book" if station == "hand" else PdaCatalog.station_name(station)
	var crates := _crate_count()
	if crates > 0:
		_title.text += "  (uses %d nearby crate%s)" % [crates, "" if crates == 1 else "s"]
	if _world == null or _world.crafting == null:
		_show_page(null)
		return
	var recipes := get_listed_recipes()
	if recipes.is_empty():
		_list.add_child(UiStyle.label("Nothing to make here yet.", UiStyle.VARIATION_DIM))
	for group: Array in PdaCatalog.group_by_category(recipes,
			func(e: Variant) -> int: return PdaCatalog.recipe_category(e as RecipeDef)):
		_list.add_child(UiStyle.label(PdaCatalog.category_name(int(group[0])), UiStyle.VARIATION_DIM))
		for r: RecipeDef in group[1]:
			_list.add_child(_make_tile(r))
	var hidden := get_hidden_count()
	_footer.text = DISCOVER_HINT % [hidden, "" if hidden == 1 else "s"] if hidden > 0 else ""
	_footer.visible = hidden > 0
	if not get_listed_recipe_ids().has(_selected_id):
		_selected_id = _first_craftable(recipes)
	_show_page(Content.get_recipe(_selected_id) if _selected_id != "" else null)


## Recipes in the index: known ones, for this station (or all of them in the backpack).
func get_listed_recipes() -> Array[RecipeDef]:
	var key := _world.local_player_key() if _world != null else ""
	return PdaCatalog.known_recipes(_world, key, "" if station == "hand" else station)


func get_listed_recipe_ids() -> Array[String]:
	var out: Array[String] = []
	for r: RecipeDef in get_listed_recipes():
		out.append(r.id)
	return out


## Locked recipes not shown (only counted in the footer).
func get_hidden_count() -> int:
	var key := _world.local_player_key() if _world != null else ""
	return PdaCatalog.hidden_recipe_count(_world, key, "" if station == "hand" else station)


func select_recipe(recipe_id: String) -> void:
	_selected_id = recipe_id
	for id: String in _tiles:
		(_tiles[id] as Button).button_pressed = id == recipe_id
	_show_page(Content.get_recipe(recipe_id))


func get_selected_recipe_id() -> String:
	return _selected_id


## True when this panel can make `r` right now (the right station, and enough of everything).
func can_craft_here(r: RecipeDef) -> bool:
	return r.station == station and missing_inputs(r).is_empty()


func missing_inputs(r: RecipeDef) -> Array[String]:
	var out: Array[String] = []
	for k: Variant in r.inputs:
		if have_count(str(k)) < int(r.inputs[k]):
			out.append(str(k))
	return out


func _first_craftable(recipes: Array[RecipeDef]) -> String:
	for r: RecipeDef in recipes:
		if can_craft_here(r):
			return r.id
	return recipes[0].id if not recipes.is_empty() else ""


func _make_tile(r: RecipeDef) -> Control:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = r.id == _selected_id
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = TILE_ICON.y + 8
	b.pressed.connect(func() -> void: select_recipe(r.id))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = TILE_ICON
	icon.set_item(PdaCatalog.output_id(r))
	row.add_child(icon)
	var title_lbl := UiStyle.label(PdaCatalog.recipe_title(r))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title_lbl)
	var craftable := can_craft_here(r)
	var mark := UiStyle.label("Ready" if craftable else ("" if r.station == station else PdaCatalog.station_name(r.station)),
		UiStyle.VARIATION_GOOD if craftable else UiStyle.VARIATION_SMALL)
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.modulate = Color.WHITE if craftable else UiStyle.COLOR_DIM
	row.add_child(mark)
	_tiles[r.id] = b
	return b


func _show_page(r: RecipeDef) -> void:
	UiStyle.clear_children(_page)
	if r == null:
		_page.add_child(UiStyle.label("Pick a recipe on the left.", UiStyle.VARIATION_DIM))
		return
	var out_id := PdaCatalog.output_id(r)
	var def: ItemDef = Content.get_item(out_id) if Content.has_item(out_id) else null
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 12)
	_page.add_child(top)
	var pic := ItemIconView.new()
	pic.custom_minimum_size = PAGE_ICON
	pic.set_item(out_id)
	top.add_child(pic)
	var head := VBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	head.add_child(UiStyle.label(PdaCatalog.recipe_title(r), UiStyle.VARIATION_HEADER))
	var makes := int(r.outputs.get(out_id, 1))
	head.add_child(UiStyle.label("Makes %d  ·  %.1f s  ·  %s" % [makes, r.craft_time, PdaCatalog.station_name(r.station)],
		UiStyle.VARIATION_DIM))
	if def != null and def.description != "":
		_page.add_child(_wrap(def.description, &""))
	if def != null and def.usage != "":
		_page.add_child(_wrap(def.usage, UiStyle.VARIATION_GOOD))
	_page.add_child(UiStyle.label("Ingredients", UiStyle.VARIATION_DIM))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 8)
	grid.add_theme_constant_override(&"v_separation", 6)
	_page.add_child(grid)
	for k: Variant in r.inputs:
		grid.add_child(_ingredient(str(k), int(r.inputs[k])))
	_page.add_child(UiStyle.spacer())
	if r.station != station:
		var where := "Make this at a %s." % PdaCatalog.station_name(r.station) if r.station != "hand" \
			else "Make this from your backpack (Tab)."
		_page.add_child(_wrap(where, UiStyle.VARIATION_WARN))
		return
	var buttons := HBoxContainer.new()
	_page.add_child(buttons)
	var ok := missing_inputs(r).is_empty()
	var one := UiStyle.button("Craft", &"AccentButton")
	one.disabled = not ok
	one.focus_mode = Control.FOCUS_NONE
	one.tooltip_text = "Shift-click: craft up to %d" % BULK_COUNT
	one.pressed.connect(func() -> void: _craft(r.id, BULK_COUNT if Input.is_key_pressed(KEY_SHIFT) else 1))
	buttons.add_child(one)
	var many := UiStyle.button("Craft x%d" % BULK_COUNT)
	many.disabled = not ok
	many.focus_mode = Control.FOCUS_NONE
	many.pressed.connect(func() -> void: _craft(r.id, BULK_COUNT))
	buttons.add_child(many)
	if not ok:
		var names: PackedStringArray = []
		for id: String in missing_inputs(r):
			names.append(Content.item_name(id))
		buttons.add_child(UiStyle.label("  Missing: " + ", ".join(names), UiStyle.VARIATION_BAD))


func _ingredient(item_id: String, need: int) -> Control:
	var have := have_count(item_id)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	# Forest-book style: click an ingredient you can make to turn to its page.
	var maker := _known_recipe_making(item_id)
	if maker != "":
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.tooltip_text = "Open the %s recipe" % Content.item_name(item_id)
		panel.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				select_recipe.call_deferred(maker))
	var row := HBoxContainer.new()
	panel.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = INGREDIENT_ICON
	icon.set_item(item_id)
	row.add_child(icon)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	col.add_child(UiStyle.label(Content.item_name(item_id)))
	col.add_child(UiStyle.label("%d / %d" % [have, need], UiStyle.VARIATION_GOOD if have >= need else UiStyle.VARIATION_BAD))
	return panel


## A listed recipe that makes `item_id` ("" if none).
func _known_recipe_making(item_id: String) -> String:
	for r: RecipeDef in get_listed_recipes():
		if r.outputs.has(item_id):
			return r.id
	return ""


func _wrap(text: String, variation: StringName) -> Label:
	var l := UiStyle.label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = PAGE_WIDTH - 24.0
	return l


func _craft(recipe_id: String, wanted: int = 1) -> void:
	if _world == null or _world.crafting == null:
		return
	var n := affordable_count(recipe_id, wanted)
	if n > 0:
		_world.crafting.request_craft(recipe_id, station_entity_id, n)


## How many of `recipe_id` (up to `wanted`) the local player can queue now: inputs in the backpack
## and free queue slots. At least 1 so a single click still reports why it failed.
func affordable_count(recipe_id: String, wanted: int) -> int:
	var r := Content.get_recipe(recipe_id)
	if r == null or wanted <= 1:
		return 1
	var n := wanted
	for k: Variant in r.inputs:
		var need := int(r.inputs[k])
		if need > 0:
			n = mini(n, have_count(str(k)) / need)
	var key := _world.local_player_key()
	n = mini(n, _world.crafting.config.max_queue - _world.crafting.get_queue(key).size())
	return maxi(n, 1)


func _crate_count() -> int:
	if station_entity_id <= 0 or _world == null or _world.crafting == null:
		return 0
	var st: Dictionary = _world.crafting.station_stock
	return int(st.get("crates", 0)) if int(st.get("entity_id", 0)) == station_entity_id else 0
