class_name LogisticsScreen
extends UiScreen
## Logistics Terminal: searchable, filtered grid of everything in the connected crates. Shows where a
## chosen item is, takes a chosen amount into the backpack and files backpack stacks into crates.
## The stock arrives as snapshots from the host (LogisticsTerminal); nothing is rebuilt without a change.

const POLL_S := 0.5
const MAX_CRATE_ROWS := 4
const DETAIL_WIDTH := 330.0
const ANY_CATEGORY := -1

var _terminal: LogisticsTerminal
var _stock: Dictionary = {}
var _selected := ""
var _wait := 0.0
var _online := false

var _search: LineEdit
var _filter: OptionButton
var _summary: Label
var _grid: StockGrid
var _empty: Label
var _detail: VBoxContainer
var _icon: ItemIconView
var _name: Label
var _totals: Label
var _amount: SpinBox
var _take: Button
var _store: Button
var _where: Label
var _locate: Button
var _deposit: Button
var _result: Label


func _init() -> void:
	screen_id = "logistics"
	title = "Logistics Terminal"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var tools := HBoxContainer.new()
	body.add_child(tools)
	_search = LineEdit.new()
	_search.placeholder_text = "Search stored items"
	_search.clear_button_enabled = true
	_search.max_length = 40
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(_on_filter_changed.unbind(1))
	tools.add_child(_search)
	_filter = OptionButton.new()
	_filter.custom_minimum_size.x = 210
	_filter.focus_mode = Control.FOCUS_NONE
	_filter.add_item("Everything", 0)
	_filter.set_item_metadata(0, ANY_CATEGORY)
	for cat: int in PdaCatalog.CATEGORY_ORDER:
		_filter.add_item(PdaCatalog.category_name(cat))
		_filter.set_item_metadata(_filter.item_count - 1, cat)
	_filter.item_selected.connect(_on_filter_changed.unbind(1))
	tools.add_child(_filter)
	_deposit = UiStyle.button("Deposit matching")
	_deposit.tooltip_text = "Store every backpack stack (not the hotbar) whose item is already in a connected crate"
	_deposit.pressed.connect(_send.bind({"action": "deposit"}))
	tools.add_child(_deposit)
	_summary = UiStyle.label("", UiStyle.VARIATION_DIM)
	_summary.add_theme_font_size_override(&"font_size", 15)
	body.add_child(_summary)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	var left := Control.new()
	row.add_child(left)
	_grid = StockGrid.new()
	_grid.picked.connect(_select)
	left.add_child(_grid)
	left.custom_minimum_size = _grid.get_combined_minimum_size()
	_empty = UiStyle.label("", UiStyle.VARIATION_DIM)
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_empty)
	_build_detail(row)
	_result = UiStyle.label("")
	body.add_child(_result)
	set_process(false)


func _build_detail(row: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.custom_minimum_size.x = DETAIL_WIDTH
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override(&"separation", 8)
	panel.add_child(_detail)
	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 12)
	_detail.add_child(head)
	_icon = ItemIconView.new()
	_icon.custom_minimum_size = Vector2(72, 72)
	head.add_child(_icon)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(text)
	_name = UiStyle.label("", UiStyle.VARIATION_HEADER)
	_name.add_theme_font_size_override(&"font_size", 21)
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(_name)
	_totals = UiStyle.label("", UiStyle.VARIATION_DIM)
	text.add_child(_totals)
	_detail.add_child(HSeparator.new())
	var line := HBoxContainer.new()
	_detail.add_child(line)
	_amount = SpinBox.new()
	_amount.min_value = 1
	_amount.rounded = true
	_amount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_amount)
	for preset: Array in [["1", 1], ["10", 10], ["Stack", 0], ["Max", -1]]:
		var b := UiStyle.button(str(preset[0]))
		b.pressed.connect(_preset.bind(int(preset[1])))
		line.add_child(b)
	_take = UiStyle.button("Take", &"AccentButton")
	_take.custom_minimum_size.y = 42
	_take.pressed.connect(_on_take)
	_detail.add_child(_take)
	_store = UiStyle.button("Store")
	_store.pressed.connect(_on_store)
	_detail.add_child(_store)
	_detail.add_child(HSeparator.new())
	_where = UiStyle.label("")
	_where.add_theme_font_size_override(&"font_size", 16)
	_where.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.add_child(_where)
	_locate = UiStyle.button("Show crates in the world")
	_locate.pressed.connect(_on_locate)
	_detail.add_child(_locate)


func _on_open(args: Dictionary) -> void:
	_terminal = world.power.get_machine(int(args.get("terminal", 0))) as LogisticsTerminal
	_stock = {}
	_selected = ""
	_result.text = ""
	_search.text = ""
	_filter.select(0)
	_wait = 0.0
	_online = is_instance_valid(_terminal) and _terminal.powered
	if is_instance_valid(_terminal):
		_terminal.stock_received.connect(_on_stock)
		_terminal.result_received.connect(_on_result)
	world.inventory.inventory_changed.connect(_on_inventory_changed)
	_refresh_list()
	set_process(true)


func _on_close() -> void:
	set_process(false)
	_search.release_focus()
	if is_instance_valid(_terminal):
		if _terminal.stock_received.is_connected(_on_stock):
			_terminal.stock_received.disconnect(_on_stock)
		if _terminal.result_received.is_connected(_on_result):
			_terminal.result_received.disconnect(_on_result)
	if world.inventory.inventory_changed.is_connected(_on_inventory_changed):
		world.inventory.inventory_changed.disconnect(_on_inventory_changed)
	_terminal = null


func _in_range() -> bool:
	var p := world.get_local_player()
	return is_instance_valid(_terminal) and p != null \
		and p.global_position.distance_to(_terminal.global_position) <= world.power.config.configure_range


func _process(delta: float) -> void:
	if not _in_range():
		close_requested.emit()
		return
	if _terminal.powered != _online:
		_online = _terminal.powered
		_refresh_list()
	_wait -= delta
	if _wait <= 0.0:
		_wait = POLL_S
		_send({"action": "sync", "rev": int(_stock.get("rev", -1))})


func _send(request: Dictionary) -> void:
	if _in_range():
		world.power.request_configure(_terminal.entity_id, request)


func _on_stock(stock: Dictionary) -> void:
	_stock = stock
	_refresh_list()


func _on_result(text: String, good: bool) -> void:
	_result.text = text
	_result.theme_type_variation = UiStyle.VARIATION_GOOD if good else UiStyle.VARIATION_WARN


func _on_inventory_changed(id: String) -> void:
	if id == InventoryService.player_inv_id(get_local_key()):
		_refresh_detail()


func _on_filter_changed() -> void:
	_refresh_list()
	_grid.scroll_to_top()


# --- List -------------------------------------------------------------------------------------------

## [[item_id, total], ...] that pass the search and the category, by category then name.
static func filtered(stock: Dictionary, text: String, category: int) -> Array:
	var needle := text.strip_edges().to_lower()
	var keyed: Array = []
	for id: String in (stock.get("items", {}) as Dictionary):
		if category != ANY_CATEGORY and PdaCatalog.item_category(id) != category:
			continue
		if needle != "" and not Content.item_name(id).to_lower().contains(needle):
			continue
		keyed.append([InventoryService.sort_key(id), id])
	keyed.sort()
	var out: Array = []
	for k: Array in keyed:
		out.append([k[1], LogisticsTerminal.total_of(stock, k[1])])
	return out


func _refresh_list() -> void:
	var waiting := _stock.is_empty()
	var entries := [] if waiting or not _online else filtered(_stock, _search.text, int(_filter.get_selected_metadata()))
	var stored := (_stock.get("items", {}) as Dictionary)
	if _selected != "" and not stored.has(_selected) and _held(_selected) == 0:
		_selected = ""
	if _selected == "" and not entries.is_empty():
		_selected = str(entries[0][0])
	_grid.set_entries(entries, _selected)
	var crates: PackedInt32Array = _stock.get("crates", PackedInt32Array())
	var used := 0
	var slots := 0
	for i in range(0, crates.size(), 3):
		used += crates[i + 1]
		slots += crates[i + 2]
	var n := crates.size() / 3
	_summary.text = "%d %s   ·   %d of %d slots used   ·   Reaches crates on this power network or within %d m" % [
		n, "crate" if n == 1 else "crates", used, slots, int(BuildService.FINISH_RADIUS)]
	if not _online:
		_empty.text = "No power\nThe terminal needs 6 W. Crates can still be opened by hand."
	elif waiting:
		_empty.text = "Reading crates..."
	elif n == 0:
		_empty.text = "No crates connected\nBuild a storage crate within %d m, or link one through power poles." % int(BuildService.FINISH_RADIUS)
	elif stored.is_empty():
		_empty.text = "The connected crates are empty"
	else:
		_empty.text = "Nothing matches"
	_empty.visible = entries.is_empty()
	_deposit.disabled = not _online or stored.is_empty()
	_refresh_detail()


# --- Detail -----------------------------------------------------------------------------------------

func _select(item_id: String) -> void:
	_selected = item_id
	_refresh_detail()
	_amount.set_value_no_signal(1)


func _held(item_id: String) -> int:
	var inv := world.inventory.get_local_inventory()
	return inv.count_of(item_id) if inv != null else 0


## How many of the selected item could be taken right now.
func _takeable() -> int:
	var inv := world.inventory.get_local_inventory()
	return mini(LogisticsTerminal.total_of(_stock, _selected), inv.space_for(_selected)) if inv != null else 0


func _refresh_detail() -> void:
	var open := _online and _selected != ""
	_detail.visible = open
	if not open:
		return
	var total := LogisticsTerminal.total_of(_stock, _selected)
	var fits := _takeable()
	_icon.set_item(_selected)
	_name.text = Content.item_name(_selected)
	_totals.text = "%d stored   ·   %d on you" % [total, _held(_selected)]
	_amount.max_value = maxi(1, fits)
	_amount.editable = fits > 0
	_take.disabled = fits <= 0
	_take.text = "Take" if fits > 0 else ("Backpack full" if total > 0 else "None left")
	var spare := _in_backpack(_selected)
	_store.text = "Store %d from backpack" % spare
	_store.disabled = spare <= 0
	var spots := _spots()
	var lines := PackedStringArray()
	for i in mini(spots.size(), MAX_CRATE_ROWS):
		lines.append("%d × in crate #%d   ·   %.0f m" % [spots[i][1], spots[i][0], spots[i][2]])
	if spots.size() > MAX_CRATE_ROWS:
		lines.append("and %d more crates" % (spots.size() - MAX_CRATE_ROWS))
	_where.text = "\n".join(lines)
	_locate.disabled = spots.is_empty()


## Count in the backpack part of the inventory (the hotbar is never filed away).
func _in_backpack(item_id: String) -> int:
	var inv := world.inventory.get_local_inventory()
	if inv == null:
		return 0
	var n := 0
	for i in range(world.inventory.hotbar_slots, inv.size()):
		var s := inv.get_slot(i)
		if str(s.get("id", "")) == item_id:
			n += int(s["count"])
	return n


## [[crate entity id, count, distance, crate node], ...] holding the selected item, nearest first.
func _spots() -> Array:
	var out: Array = []
	if not is_instance_valid(_terminal):
		return out
	var where: PackedInt32Array = (_stock.get("items", {}) as Dictionary).get(_selected, PackedInt32Array())
	for i in range(0, where.size(), 2):
		var crate := world.power.get_machine(where[i])
		if crate != null:
			out.append([where[i], where[i + 1], crate.global_position.distance_to(_terminal.global_position), crate])
	return out


func _preset(n: int) -> void:
	var def := Content.get_item(_selected)
	match n:
		0:
			_amount.value = def.max_stack if def != null else 1
		-1:
			_amount.value = _amount.max_value
		_:
			_amount.value = n


func _on_take() -> void:
	_amount.apply()
	_send({"action": "take", "item": _selected, "count": int(_amount.value)})


func _on_store() -> void:
	_send({"action": "store", "item": _selected})


## Outline the crates and close the screen, so the markers are what the player sees next.
func _on_locate() -> void:
	var spots := _spots()
	if spots.is_empty():
		return
	var targets: Array = []
	for s: Array in spots:
		targets.append([(s[3] as Machine).global_transform, "%d  %s" % [s[1], Content.item_name(_selected)]])
	CrateHighlight.show_on(_terminal, targets)
	close_requested.emit()
