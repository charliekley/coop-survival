class_name DiscoveriesPanel
extends HBoxContainer
## PDA Discoveries: the scanner readouts of the landmarks you have surveyed (StoryService.SURVEY_ARC)
## and of the Tender relics you have scanned (RELIC_ARC, under their own heading), with how many are left, a NEW marker on entries you haven't opened and a reader page.
## Opening an entry marks it read (StoryService.request_mark_read); `unread_changed` lets the PDA
## show the count on its tab.

signal unread_changed(count: int)

const INDEX_WIDTH := 290.0
const LIST_MIN_HEIGHT := 300.0
const ROW_HEIGHT := 44.0
const READER_TEXT_WIDTH := 520.0
const NEW_TAG := "NEW"
const WRECK_HEADER := "Meridian wreck"
const RELIC_HEADER := "Tender relics"
const EMPTY_HINT := "Nothing surveyed yet. Strange places stand out in every biome: hold the scanner on one to survey it."

var _world: World
var _list: VBoxContainer
var _count_lbl: Label
var _title_lbl: Label
var _meta_lbl: Label
var _body_lbl: Label
var _rewards: Label
var _selected: String = ""
var _rows: Dictionary = {}  # log id -> Button


func setup(world: World) -> void:
	_world = world
	if _list == null:
		_build()
		if _story() != null:
			_story().log_collected.connect(func(key: String, _id: String) -> void: _on_story_changed(key))
			_story().logs_read_changed.connect(_on_story_changed)
	refresh()


func _build() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 12)
	var index := VBoxContainer.new()
	index.custom_minimum_size.x = INDEX_WIDTH
	add_child(index)
	index.add_child(UiStyle.label("Discoveries", UiStyle.VARIATION_HEADER))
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
	_meta_lbl = UiStyle.label("", UiStyle.VARIATION_DIM)
	pv.add_child(_meta_lbl)
	_body_lbl = UiStyle.label("")
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.custom_minimum_size.x = READER_TEXT_WIDTH
	_body_lbl.add_theme_color_override(&"font_color", UiStyle.COLOR_TEAL)
	_body_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var body_scroll := ScrollContainer.new()
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.add_child(_body_lbl)
	pv.add_child(body_scroll)
	pv.add_child(HSeparator.new())
	_rewards = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_rewards.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(_rewards)


func _story() -> StoryService:
	return _world.story if _world != null else null


func _key() -> String:
	return _world.local_player_key() if _world != null else ""


func _on_story_changed(key: String) -> void:
	if key == _key():
		refresh()


## Found entries: landmark surveys in survey order, then relic readouts.
func get_entries() -> Array[DataLogDef]:
	var out: Array[DataLogDef] = []
	var story := _story()
	if story == null:
		return out
	for arc: String in StoryService.DISCOVERY_ARCS:
		out.append_array(story.get_collected_in_arc(_key(), arc))
	return out


func _unread_ids() -> PackedStringArray:
	var out := PackedStringArray()
	var story := _story()
	if story == null:
		return out
	for arc: String in StoryService.DISCOVERY_ARCS:
		out.append_array(story.get_unread_logs(_key(), arc))
	return out


func get_unread_count() -> int:
	return _unread_ids().size()


func _count_text(entries: Array[DataLogDef]) -> String:
	var relics := 0
	var wreck := 0
	for def: DataLogDef in entries:
		if def.arc == StoryService.RELIC_ARC:
			relics += 1
		elif def.arc == StoryService.WRECK_ARC:
			wreck += 1
	var text := "%d of %d sites surveyed" % [entries.size() - relics - wreck, StoryService.count_in_arc(StoryService.SURVEY_ARC)]
	if relics > 0:
		text += "\n%d of %d relics read" % [relics, StoryService.count_in_arc(StoryService.RELIC_ARC)]
	if wreck > 0:
		text += "\n%d of %d wreck readouts" % [wreck, StoryService.count_in_arc(StoryService.WRECK_ARC)]
	return text


func get_selected_id() -> String:
	return _selected


func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_rows.clear()
	var entries := get_entries()
	_count_lbl.text = _count_text(entries)
	if _world != null and _world.survival != null and _story() != null:
		var count := _story().survey_count(_key())
		var rows := PackedStringArray(["FIELD SURVEY   /   SUIT UPGRADES"])
		var rewards := _world.survival.survey_rewards()
		for n: int in rewards:
			rows.append("%s    %s" % ["ACTIVE" if n <= count else "%d / %d" % [count, n], rewards[n]])
		_rewards.text = "\n".join(rows)
	var ids: Array[String] = []
	var relic_header := false
	var wreck_header := false
	for def: DataLogDef in entries:
		if def.arc == StoryService.RELIC_ARC and not relic_header:
			relic_header = true
			_list.add_child(UiStyle.label(RELIC_HEADER, UiStyle.VARIATION_DIM))
		elif def.arc == StoryService.WRECK_ARC and not wreck_header:
			wreck_header = true
			_list.add_child(UiStyle.label(WRECK_HEADER, UiStyle.VARIATION_DIM))
		ids.append(def.id)
		_list.add_child(_make_row(def))
	if entries.is_empty():
		var hint := UiStyle.label(EMPTY_HINT, UiStyle.VARIATION_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size.x = INDEX_WIDTH - UiStyle.SPACING * 2
		_list.add_child(hint)
	if not ids.has(_selected):
		_selected = ids[0] if not ids.is_empty() else ""
	_show(_selected, false)
	unread_changed.emit(get_unread_count())


## The tab was opened: show the first unread entry (else the current one) and mark it read.
func open() -> void:
	refresh()
	var unread := _unread_ids()
	if _selected != "":
		select_entry(unread[0] if not unread.is_empty() else _selected)


## Opens an entry on the reader page and marks it read.
func select_entry(log_id: String) -> void:
	_show(log_id, true)


func _show(log_id: String, mark_read: bool) -> void:
	_selected = log_id
	for id: String in _rows:
		(_rows[id] as Button).button_pressed = id == log_id
	var def := Content.get_log(log_id) if log_id != "" else null
	if def == null:
		_title_lbl.text = "No discoveries"
		_meta_lbl.text = ""
		_body_lbl.text = ""
		return
	_title_lbl.text = def.display_name
	_meta_lbl.text = "%s  -  %s" % [def.author, def.timestamp]
	_body_lbl.text = def.body
	var story := _story()
	if mark_read and story != null and not story.is_log_read(_key(), log_id):
		story.request_mark_read(log_id)


func _make_row(def: DataLogDef) -> Control:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = ROW_HEIGHT
	b.pressed.connect(func() -> void: select_entry(def.id))
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = UiStyle.SPACING
	row.offset_right = -UiStyle.SPACING
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var title_lbl := UiStyle.label(def.display_name)
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_vertical = Control.SIZE_FILL
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title_lbl)
	var story := _story()
	if story != null and not story.is_log_read(_key(), def.id):
		var tag := UiStyle.label(NEW_TAG, UiStyle.VARIATION_SMALL)
		tag.add_theme_color_override(&"font_color", UiStyle.COLOR_AMBER)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tag.size_flags_vertical = Control.SIZE_FILL
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(tag)
	_rows[def.id] = b
	return b
