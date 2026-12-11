class_name DirectivesPanel
extends HBoxContainer
## PDA "Pod" tab: the escape pod computer's directive log. An index of the chain (done, current, and
## the rest still locked) and a page with the selected directive's system line, status, progress and
## longer readout. Read-only: progress comes from DirectiveService.

const INDEX_WIDTH := 300.0
const LIST_MIN_HEIGHT := 300.0
const ROW_HEIGHT := 40.0
const READER_TEXT_WIDTH := 520.0
const HEADER := "Pod systems: directives"
const COUNT_TEXT := "%d of %d complete"
const ALL_DONE := "All directives complete. Pod systems standing by."
const LOCKED_TEXT := "[ ]  Awaiting prior directive"
const MARK_DONE := "[x]  "
const MARK_CURRENT := "[>]  "
const STATUS_DONE := "COMPLETE"
const STATUS_ACTIVE := "ACTIVE"

var _world: World
var _list: VBoxContainer
var _count_lbl: Label
var _title_lbl: Label
var _status_lbl: Label
var _line_lbl: Label
var _progress_lbl: Label
var _body_lbl: Label
var _selected: String = ""
## The reader stays on a row the player picked; otherwise it follows the current directive.
var _pinned: bool = false
var _rows: Dictionary = {}  # directive id -> Button


func setup(world: World) -> void:
	_world = world
	if _list == null:
		_build()
		var svc := _service()
		if svc != null:
			svc.directives_changed.connect(func(key: String) -> void:
				if key == _key():
					refresh())
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 12)
	var index := VBoxContainer.new()
	index.custom_minimum_size.x = INDEX_WIDTH
	add_child(index)
	index.add_child(UiStyle.label(HEADER, UiStyle.VARIATION_HEADER))
	_count_lbl = UiStyle.label("", UiStyle.VARIATION_DIM)
	index.add_child(_count_lbl)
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
	_title_lbl = UiStyle.label("", UiStyle.VARIATION_TITLE)
	pv.add_child(_title_lbl)
	_status_lbl = UiStyle.label("", UiStyle.VARIATION_SMALL)
	pv.add_child(_status_lbl)
	_line_lbl = UiStyle.label("")
	_line_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line_lbl.custom_minimum_size.x = READER_TEXT_WIDTH
	_line_lbl.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	pv.add_child(_line_lbl)
	_progress_lbl = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_progress_lbl.add_theme_color_override(&"font_color", UiStyle.COLOR_AMBER)
	pv.add_child(_progress_lbl)
	_body_lbl = UiStyle.label("")
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.custom_minimum_size.x = READER_TEXT_WIDTH
	_body_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var body_scroll := ScrollContainer.new()
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(_body_lbl)
	pv.add_child(body_scroll)


func _service() -> DirectiveService:
	return _world.story.directives if _world != null and _world.story != null else null


func _key() -> String:
	return _world.local_player_key() if _world != null else ""


## The PDA tab was opened: show the current directive.
func open() -> void:
	_pinned = false
	refresh()


## Rebuilds the index and shows the current directive (or keeps the reader on the selected one).
func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_rows.clear()
	var svc := _service()
	if svc == null:
		return
	var key := _key()
	var current := svc.get_current(key)
	var done := 0
	for def: DirectiveDef in svc.chain:
		var is_done := svc.is_done(key, def.id)
		if is_done:
			done += 1
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = ROW_HEIGHT
		b.focus_mode = Control.FOCUS_NONE
		b.toggle_mode = true
		if is_done:
			b.text = MARK_DONE + def.display_name
			b.add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN)
		elif def == current:
			b.text = MARK_CURRENT + def.display_name
			b.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
		else:
			b.text = LOCKED_TEXT
			b.disabled = true
		var id := def.id
		b.pressed.connect(func() -> void:
			_pinned = true
			show_directive(id))
		_list.add_child(b)
		_rows[def.id] = b
	_count_lbl.text = COUNT_TEXT % [done, svc.chain.size()] if current != null or not svc.has_record(key) else ALL_DONE
	var target := _selected if _pinned else ""
	if target == "" or not _rows.has(target) or (_rows[target] as Button).disabled:
		target = current.id if current != null else (svc.chain.back().id if not svc.chain.is_empty() else "")
	show_directive(target)


func show_directive(directive_id: String) -> void:
	var svc := _service()
	var def := svc.get_def(directive_id) if svc != null else null
	_selected = directive_id if def != null else ""
	for id: String in _rows:
		(_rows[id] as Button).set_pressed_no_signal(id == _selected)
	if def == null:
		_title_lbl.text = ""
		_status_lbl.text = ""
		_line_lbl.text = ""
		_progress_lbl.text = ""
		_body_lbl.text = ""
		return
	var key := _key()
	var is_done := svc.is_done(key, def.id)
	_title_lbl.text = def.display_name
	_status_lbl.text = STATUS_DONE if is_done else STATUS_ACTIVE
	_status_lbl.add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN if is_done else UiStyle.COLOR_TEAL)
	_line_lbl.text = def.text
	_progress_lbl.text = "" if is_done else DirectivePanel.progress_text(svc, key, def)
	_progress_lbl.visible = _progress_lbl.text != ""
	_body_lbl.text = def.description + ("" if is_done or def.hint == "" else "\n\n" + DirectivePanel.HINT_PREFIX + def.hint)


func get_selected() -> String:
	return _selected


func get_row_count() -> int:
	return _rows.size()


func get_row_text(directive_id: String) -> String:
	return (_rows[directive_id] as Button).text if _rows.has(directive_id) else ""


func get_count_text() -> String:
	return _count_lbl.text


func get_line_text() -> String:
	return _line_lbl.text
