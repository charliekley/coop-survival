class_name StockGrid
extends HBoxContainer
## Virtualised item grid: a fixed pool of cells shows a window of any number of entries, so the cost of
## a refresh is the same for 10 items or 1000. The wheel and the bar scroll by whole rows.

signal picked(item_id: String)

const COLUMNS := 4
const ROWS := 6
const CELL_SIZE := Vector2(146, 58)
const ICON_SIZE := Vector2(42, 42)
const GAP := 6

var _columns := COLUMNS
var _rows := ROWS
var _entries: Array = []  # [[item_id, count], ...]
var _cells: Array[Button] = []
var _icons: Array[ItemIconView] = []
var _names: Array[Label] = []
var _counts: Array[Label] = []
var _bar: VScrollBar
var _selected := ""


func _init(columns: int = COLUMNS, rows: int = ROWS) -> void:
	_columns = columns
	_rows = rows
	add_theme_constant_override(&"separation", GAP)
	var grid := GridContainer.new()
	grid.columns = _columns
	grid.add_theme_constant_override(&"h_separation", GAP)
	grid.add_theme_constant_override(&"v_separation", GAP)
	grid.custom_minimum_size = Vector2(_columns, _rows) * (CELL_SIZE + Vector2.ONE * GAP) - Vector2.ONE * GAP
	add_child(grid)
	for i in _columns * _rows:
		grid.add_child(_make_cell(i))
	_bar = VScrollBar.new()
	_bar.step = 1.0
	_bar.custom_minimum_size.x = 12
	_bar.value_changed.connect(_on_scrolled)
	add_child(_bar)


func _make_cell(index: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CELL_SIZE
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_on_pressed.bind(index))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.offset_top = 2
	row.offset_bottom = -4
	row.add_theme_constant_override(&"separation", 6)
	b.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = ICON_SIZE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override(&"separation", -4)
	row.add_child(text)
	var title := UiStyle.label("", UiStyle.VARIATION_SMALL)
	title.add_theme_font_size_override(&"font_size", 13)
	title.add_theme_constant_override(&"line_spacing", -4)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 2
	title.custom_minimum_size.x = CELL_SIZE.x - ICON_SIZE.x - 20.0
	text.add_child(title)
	var count := UiStyle.label("", UiStyle.VARIATION_GOOD)
	text.add_child(count)
	_cells.append(b)
	_icons.append(icon)
	_names.append(title)
	_counts.append(count)
	return b


## Shows `entries` ([[item_id, count], ...]) and keeps the scroll position where possible.
func set_entries(entries: Array, selected: String) -> void:
	_entries = entries
	_selected = selected
	var rows := ceili(float(entries.size()) / _columns)
	_bar.max_value = maxi(rows, _rows)
	_bar.page = _rows
	_bar.modulate.a = 1.0 if rows > _rows else 0.0
	_bar.set_value_no_signal(clampf(_bar.value, 0.0, maxf(0.0, rows - _rows)))
	_draw_window()


func scroll_to_top() -> void:
	_bar.set_value_no_signal(0.0)
	_draw_window()


func get_entries() -> Array:
	return _entries


## Item ids in the visible cells (tests).
func visible_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for i in _cells.size():
		if _cells[i].visible:
			out.append(_icons[i].get_item_id())
	return out


func _first() -> int:
	return int(_bar.value) * _columns


func _draw_window() -> void:
	var first := _first()
	for i in _cells.size():
		var at := first + i
		var cell := _cells[i]
		cell.visible = at < _entries.size()
		if not cell.visible:
			continue
		var id := str(_entries[at][0])
		if _icons[i].get_item_id() != id:
			_icons[i].set_item(id)
			_names[i].text = Content.item_name(id)
			cell.tooltip_text = _names[i].text
		_counts[i].text = str(_entries[at][1])
		cell.set_pressed_no_signal(id == _selected)


func _on_scrolled(_value: float) -> void:
	_draw_window()


func _on_pressed(index: int) -> void:
	var at := _first() + index
	if at < 0 or at >= _entries.size():
		return
	Sfx.play_ui(get_window(), UiStyle.CLICK_SOUND)
	_selected = str(_entries[at][0])
	_draw_window()
	picked.emit(_selected)


func _input(event: InputEvent) -> void:
	# Cells swallow the wheel, so catch it while the pointer is over the grid.
	if is_visible_in_tree() and event is InputEventMouseButton and get_global_rect().has_point((event as InputEventMouseButton).global_position):
		_wheel(event)


func _wheel(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or _bar.max_value <= _bar.page:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_bar.value -= 1.0
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_bar.value += 1.0
	else:
		return
	get_viewport().set_input_as_handled()
