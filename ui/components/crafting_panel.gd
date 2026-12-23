class_name CraftingPanel
extends HBoxContainer
## Crafting book (PDA). Left: an index of the recipes you know, by section: standard recipes plus
## those your blueprints unlocked; locked ones stay hidden and are only counted. Right: the open
## recipe's page with a big picture, what it is, its ingredients (have / need) and where it's made.
## In the backpack ("hand") it lists every known recipe and crafts the hand ones; at a station it
## lists that station's recipes, and "have" also counts the storage crates around it.

signal toast(text: String)

const LIST_MIN_HEIGHT := 300.0
const PAGE_SIZE := 9
const INDEX_WIDTH := 448.0
const PAGE_WIDTH := 470.0
const TILE_ICON := Vector2(48, 48)
const PAGE_ICON := Vector2(96, 96)
const INGREDIENT_ICON := Vector2(44, 44)
const DISCOVER_HINT := "%d undiscovered design%s"

## "Craft x5" button and shift-click queue up to this many.
const BULK_COUNT := 5
## How often (s) an open station panel re-asks the server for the nearby crate totals.
const STOCK_REFRESH_S := 1.0
const QUEUE_BAR_HEIGHT := 10.0
const MSEC_PER_S := 1000.0

var station: String = "hand"
var station_entity_id: int = 0

var _world: World
var _list: GridContainer
var _tabs: HFlowContainer
var _pager: HBoxContainer
var _trail: Array[String] = []
var _category := -1
var _offset := 0
var _page: VBoxContainer
var _dirty: bool = false
var _title: Label
var _footer: Label
var _queue_label: Label
var _cancel: MenuButton
var _search: LineEdit
var _starred: Button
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
	if _search != null:
		_search.clear()
		_starred.set_pressed_no_signal(false)
	_trail.clear()
	_category = -1
	_offset = 0
	_request_stock()
	if _world != null and _world.story != null:
		var step := _world.story.directives.get_current(_world.local_player_key())
		if station == CraftingService.POD_STATION and not _world.story.compass_online(_world.local_player_key()):
			_selected_id = "scanner"
		elif step != null and step.kind == DirectiveDef.KIND_CRAFT:
			_selected_id = step.target
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 12)
	var index := VBoxContainer.new()
	index.custom_minimum_size.x = INDEX_WIDTH
	add_child(index)
	_title = UiStyle.label("Crafting", UiStyle.VARIATION_SMALL)
	index.add_child(_title)
	var filters := HBoxContainer.new()
	index.add_child(filters)
	_search = LineEdit.new()
	_search.placeholder_text = "Find a recipe"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_text: String) -> void: _filter_changed())
	filters.add_child(_search)
	_starred = UiStyle.button("Favorites")
	_starred.toggle_mode = true
	_starred.pressed.connect(_filter_changed)
	filters.add_child(_starred)
	_tabs = HFlowContainer.new()
	index.add_child(_tabs)
	_list = GridContainer.new()
	_list.columns = 3
	_list.add_theme_constant_override(&"h_separation", 6)
	_list.add_theme_constant_override(&"v_separation", 6)
	index.add_child(_list)
	_pager = HBoxContainer.new()
	_pager.alignment = BoxContainer.ALIGNMENT_CENTER
	index.add_child(_pager)
	index.add_child(UiStyle.spacer())
	_footer = UiStyle.label("", UiStyle.VARIATION_DIM)
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer.custom_minimum_size.x = INDEX_WIDTH
	index.add_child(_footer)
	_queue_label = UiStyle.label("", UiStyle.VARIATION_DIM)
	_queue_label.visible = false
	var queue_row := HBoxContainer.new()
	index.add_child(queue_row)
	_queue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_queue_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	queue_row.add_child(_queue_label)
	_cancel = MenuButton.new()
	_cancel.text = "Queue"
	_cancel.visible = false
	_cancel.about_to_popup.connect(_list_jobs)
	_cancel.get_popup().index_pressed.connect(_queue_action)
	queue_row.add_child(_cancel)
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
	if _world.crafting != null and not _world.crafting.station_stock_received.is_connected(_on_stock_received):
		_world.crafting.station_stock_received.connect(_on_stock_received)


var _last_stock: Dictionary = {}


func _on_stock_received(entity_id: int, counts: Dictionary, crates: int) -> void:
	if entity_id != station_entity_id:
		return
	var current := {"id": entity_id, "counts": counts, "crates": crates}
	if current != _last_stock:
		_last_stock = current
		_on_changed()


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
	_cancel.visible = _queue_bar.visible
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


	if p >= 1.0 and r != null:
		var inv := _world.inventory.get_local_inventory()
		if inv != null and not inv.can_add_all(job.get("result", r.outputs)):
			_queue_label.text = "Backpack full · Make room for " + PdaCatalog.recipe_title(r)


func _list_jobs() -> void:
	var popup := _cancel.get_popup()
	popup.clear()
	var jobs := _world.crafting.get_queue(_world.local_player_key())
	for index in jobs.size():
		var job: Dictionary = jobs[index]
		var recipe := Content.get_recipe(str(job.recipe))
		if recipe == null:
			continue
		var seconds := float(job.duration) * (1.0 - _queue_bar.value) if index == 0 else float(job.duration)
		var title := "%d. %s   ·   %.1f s" % [index + 1, PdaCatalog.recipe_title(recipe), seconds]
		popup.add_item(title + "     Cancel and refund", int(job.ticket))
		if index >= 2:
			popup.add_item("    Make next   ·   " + PdaCatalog.recipe_title(recipe))
			popup.set_item_metadata(popup.item_count - 1, job.ticket)


func _queue_action(index: int) -> void:
	var popup := _cancel.get_popup()
	var promote: Variant = popup.get_item_metadata(index)
	if promote == null:
		_world.crafting.request_cancel(popup.get_item_id(index))
	else:
		_world.crafting.request_next(int(promote))


func _filter_changed() -> void:
	_offset = 0
	_category = -1
	_trail.clear()
	refresh()


func _toggle_favorite(id: String) -> void:
	var ids: Array = Settings.get_value("favorite_recipes", []).duplicate()
	if ids.has(id):
		ids.erase(id)
	else:
		ids.append(id)
	Settings.set_value("favorite_recipes", ids)
	refresh()


func _filtered() -> Array[RecipeDef]:
	var recipes := get_listed_recipes()
	var query := _search.text.strip_edges()
	var ids: Array = Settings.get_value("favorite_recipes", [])
	return recipes.filter(func(r: RecipeDef) -> bool:
		return (not _starred.button_pressed or ids.has(r.id)) and (query.is_empty() or PdaCatalog.recipe_title(r).findn(query) >= 0))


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
	UiStyle.clear_children(_tabs)
	UiStyle.clear_children(_pager)
	var crates := _crate_count()
	_title.text = "Crafting book" if station == "hand" else "Backpack"
	if crates > 0:
		_title.text += " + %d nearby crate%s" % [crates, "" if crates == 1 else "s"]
	_title.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	if _world == null or _world.crafting == null:
		_show_page(null)
		return
	var recipes := _filtered()
	if not recipes.any(func(r: RecipeDef) -> bool: return r.id == _selected_id):
		_selected_id = _first_craftable(recipes)
	var groups := PdaCatalog.group_by_category(recipes,
			func(e: Variant) -> int: return PdaCatalog.recipe_category(e as RecipeDef))
	if _category < 0 and _selected_id != "":
		_category = PdaCatalog.recipe_category(Content.get_recipe(_selected_id))
	if not groups.is_empty() and not groups.any(func(g: Array) -> bool: return g[0] == _category):
		_category = groups[0][0]
	for group: Array in groups:
		var cat := int(group[0])
		var label := PdaCatalog.category_name(cat)
		if cat == ItemDef.Category.CONSUMABLE:
			label = "Supplies"
		if cat == ItemDef.Category.EQUIPMENT:
			label = "Gear"
		var tab := UiStyle.button(label, &"AccentButton" if cat == _category else &"")
		tab.pressed.connect(_browse.bind(cat, 0))
		_tabs.add_child(tab)
		if cat != _category:
			continue
		var items: Array = group[1]
		for i in items.size():
			if items[i].id == _selected_id:
				_offset = i / PAGE_SIZE * PAGE_SIZE
		_offset = clampi(_offset, 0, items.size() - 1)
		var end := mini(items.size(), _offset + PAGE_SIZE)
		for i in range(_offset, end):
			_list.add_child(_make_tile(items[i]))
		if items.size() > PAGE_SIZE:
			var prev := UiStyle.button("‹")
			prev.disabled = _offset == 0
			prev.pressed.connect(_browse.bind(cat, _offset - PAGE_SIZE))
			_pager.add_child(prev)
			_pager.add_child(UiStyle.label("%d / %d" % [1 + _offset / PAGE_SIZE, ceili(float(items.size()) / PAGE_SIZE)]))
			var next := UiStyle.button("›")
			next.disabled = end >= items.size()
			next.pressed.connect(_browse.bind(cat, end))
			_pager.add_child(next)
	_pager.visible = _pager.get_child_count() > 0
	if recipes.is_empty():
		_tabs.add_child(UiStyle.label("No matches" if _starred.button_pressed or not _search.text.is_empty() else "No designs recovered", UiStyle.VARIATION_DIM))
	var hidden := get_hidden_count()
	_footer.text = DISCOVER_HINT % [hidden, "" if hidden == 1 else "s"] if hidden > 0 else ""
	_footer.remove_theme_color_override(&"font_color")
	if station == CraftingService.POD_STATION:
		_footer.add_theme_color_override(&"font_color", UiStyle.COLOR_AMBER)
		_footer.text = "Emergency prints only"
	elif station == CraftingService.FULL_STATION:
		_footer.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
		_footer.text = "Basic prints   ·   −25% time"
		if hidden > 0:
			_footer.text += "    /    %d undiscovered" % hidden
	_footer.visible = _footer.text != ""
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


func _browse(category: int, offset: int) -> void:
	var items := _filtered().filter(func(r: RecipeDef) -> bool: return PdaCatalog.recipe_category(r) == category)
	if offset >= 0 and offset < items.size():
		select_recipe(items[offset].id)


func select_recipe(recipe_id: String) -> void:
	_trail.clear()
	_open_design(recipe_id)


func _open_design(recipe_id: String) -> void:
	if not get_listed_recipe_ids().has(recipe_id):
		return
	_selected_id = recipe_id
	_category = -1
	refresh()


func _follow(id: String) -> void:
	if _selected_id != id:
		_search.clear()
		_starred.set_pressed_no_signal(false)
		_trail.append(_selected_id)
		_open_design(id)


func _back() -> void:
	if not _trail.is_empty():
		_open_design(_trail.pop_back())


func get_selected_recipe_id() -> String:
	return _selected_id


## True when this panel can make `r` right now (the right station, and enough of everything).
func can_craft_here(r: RecipeDef) -> bool:
	return CraftingService.supports(station, r.station) and missing_inputs(r).is_empty()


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
	b.custom_minimum_size = Vector2(144, 104)
	b.tooltip_text = PdaCatalog.recipe_title(r)
	b.pressed.connect(select_recipe.bind(r.id))
	var row := VBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.offset_left = 4
	row.offset_right = -4
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 1)
	b.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = TILE_ICON
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.set_item(PdaCatalog.output_id(r))
	row.add_child(icon)
	var title_lbl := UiStyle.label(PdaCatalog.recipe_title(r), UiStyle.VARIATION_SMALL)
	if title_lbl.text.length() > 14:
		title_lbl.add_theme_font_size_override(&"font_size", 13)
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title_lbl)
	var missing := missing_inputs(r).size()
	var tag := "%d / %d ready" % [r.inputs.size() - missing, r.inputs.size()]
	if not CraftingService.supports(station, r.station):
		tag = PdaCatalog.station_name(r.station)
	elif missing == 0:
		tag = "Ready"
	var mark := UiStyle.label(tag, UiStyle.VARIATION_SMALL)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.modulate = UiStyle.COLOR_GREEN if tag == "Ready" else UiStyle.COLOR_DIM
	row.add_child(mark)
	_tiles[r.id] = b
	return b


func _show_page(r: RecipeDef) -> void:
	UiStyle.clear_children(_page)
	if r == null:
		_page.add_child(UiStyle.label("Pick a recipe on the left.", UiStyle.VARIATION_DIM))
		return
	if not _trail.is_empty():
		var back := UiStyle.button("‹   " + PdaCatalog.recipe_title(Content.get_recipe(_trail.back())))
		back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		back.pressed.connect(_back)
		_page.add_child(back)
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
	var favorite := UiStyle.button("Unstar" if Settings.get_value("favorite_recipes", []).has(r.id) else "Star")
	favorite.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	favorite.tooltip_text = "Toggle favorite"
	favorite.pressed.connect(_toggle_favorite.bind(r.id))
	top.add_child(favorite)
	head.add_child(UiStyle.label(PdaCatalog.recipe_title(r), UiStyle.VARIATION_HEADER))
	var makes := int(r.outputs.get(out_id, 1))
	var seconds := _world.crafting.duration(r, station)
	var source := PdaCatalog.station_name(station if CraftingService.supports(station, r.station) else r.station)
	head.add_child(UiStyle.label("Makes %d  ·  %.1f s  ·  %s" % [makes, seconds, source],
		UiStyle.VARIATION_DIM))
	if def != null and def.description != "":
		_page.add_child(_wrap(def.description, &""))
	if def != null and GearTradeoffs.is_side_grade(def):
		var tradeoffs := GearTradeoffs.new()
		tradeoffs.show_item(def, ItemCard.TEXT_WIDTH)
		_page.add_child(tradeoffs)
	var ingredients := HBoxContainer.new()
	_page.add_child(ingredients)
	ingredients.add_child(UiStyle.label("Ingredients", UiStyle.VARIATION_DIM))
	ingredients.add_child(UiStyle.spacer())
	var pinned := _world.crafting.pinned_recipe == r.id
	var pin := UiStyle.button("Unpin" if pinned else "Track recipe")
	pin.pressed.connect(func() -> void:
		_world.crafting.pinned_recipe = "" if pinned else r.id
		refresh())
	ingredients.add_child(pin)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 8)
	grid.add_theme_constant_override(&"v_separation", 6)
	_page.add_child(grid)
	for k: Variant in r.inputs:
		grid.add_child(_ingredient(str(k), int(r.inputs[k])))
	_page.add_child(UiStyle.spacer())
	if not CraftingService.supports(station, r.station):
		var where := "Make this at a %s." % PdaCatalog.station_name(r.station) if r.station != "hand" \
			else "Make this from your backpack (Tab)."
		if r.station == CraftingService.POD_STATION:
			where = "Use the damaged fabricator inside the escape pod or a full fabricator."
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
	var count := affordable_count(r.id, BULK_COUNT) if ok else 0
	var many := UiStyle.button("Craft x%d" % count)
	many.visible = count > 1
	many.focus_mode = Control.FOCUS_NONE
	many.pressed.connect(func() -> void: _craft(r.id, BULK_COUNT))
	buttons.add_child(many)
	if not ok:
		var plan := _world.crafting.plan_parts(_world.local_player_key(), r.id, station, have_count)
		if not plan.is_empty():
			var costs := PackedStringArray()
			for item: String in plan.paid:
				costs.append("%d %s" % [plan.paid[item], Content.item_name(item)])
			var combined := UiStyle.button("Craft with parts   ·   %.1f s" % plan.seconds, &"AccentButton")
			combined.pressed.connect(_world.crafting.request_with_parts.bind(r.id, station_entity_id, plan.paid))
			buttons.add_child(combined)
			_page.add_child(_wrap("Total cost   ·   " + ", ".join(costs), UiStyle.VARIATION_DIM))
			return
		var names: PackedStringArray = []
		for id: String in missing_inputs(r):
			names.append(Content.item_name(id))
		var missing := UiStyle.label("Missing   ·   " + ", ".join(names), UiStyle.VARIATION_BAD)
		missing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		missing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		missing.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		buttons.add_child(missing)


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
				_follow.call_deferred(maker))
	var row := HBoxContainer.new()
	panel.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = INGREDIENT_ICON
	icon.set_item(item_id)
	row.add_child(icon)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	col.add_child(UiStyle.label(Content.item_name(item_id) + ("   ›" if maker != "" else "")))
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
