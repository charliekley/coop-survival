class_name LogsScreen
extends UiScreen
## Data logs (L): collected logs grouped by arc and ordered, with a reader pane.
## Opened with {"log_id"} to jump straight to one log.

var _list: VBoxContainer
var _title_lbl: Label
var _meta_lbl: Label
var _text_lbl: RichTextLabel
var _selected: String = ""


func _init() -> void:
	screen_id = "log"
	title = "Logs"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	var scroll := make_scroll(420)
	scroll.size_flags_horizontal = Control.SIZE_FILL
	scroll.custom_minimum_size.x = 300
	row.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	var reader := PanelContainer.new()
	reader.theme_type_variation = &"InnerPanel"
	reader.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(reader)
	var rv := VBoxContainer.new()
	reader.add_child(rv)
	_title_lbl = UiStyle.label("", UiStyle.VARIATION_HEADER)
	rv.add_child(_title_lbl)
	_meta_lbl = UiStyle.label("", UiStyle.VARIATION_DIM)
	rv.add_child(_meta_lbl)
	_text_lbl = RichTextLabel.new()
	_text_lbl.fit_content = false
	_text_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_lbl.bbcode_enabled = false
	rv.add_child(_text_lbl)


func _on_open(p_data: Dictionary) -> void:
	_selected = str(p_data.get("log_id", _selected))
	refresh()


func collected_ids() -> PackedStringArray:
	if world == null or world.story == null:
		return PackedStringArray()
	return world.story.get_collected_logs(get_local_key())


func refresh() -> void:
	UiStyle.clear_children(_list)
	var ids := collected_ids()
	var by_arc: Dictionary = {}
	for id: String in ids:
		var def := Content.get_log(id)
		if def == null:
			continue
		if not by_arc.has(def.arc):
			by_arc[def.arc] = []
		(by_arc[def.arc] as Array).append(def)
	if by_arc.is_empty():
		_list.add_child(UiStyle.label("No logs collected yet. Explore the wreck.", UiStyle.VARIATION_DIM))
		_show_log("")
		return
	var arcs: Array = by_arc.keys()
	arcs.sort()
	if _selected == "" or not ids.has(_selected):
		_selected = ""
	for arc: String in arcs:
		_list.add_child(UiStyle.label(arc.capitalize(), UiStyle.VARIATION_HEADER))
		var defs: Array = by_arc[arc]
		defs.sort_custom(func(a: DataLogDef, b: DataLogDef) -> bool: return a.order < b.order)
		for def: DataLogDef in defs:
			if _selected == "":
				_selected = def.id
			var b := UiStyle.button(def.display_name if def.display_name != "" else def.id)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func() -> void: _show_log(def.id))
			_list.add_child(b)
	_show_log(_selected)


func _show_log(log_id: String) -> void:
	_selected = log_id
	var def := Content.get_log(log_id) if log_id != "" else null
	if def == null:
		_title_lbl.text = "Select a log"
		_meta_lbl.text = ""
		_text_lbl.text = ""
		return
	_title_lbl.text = def.display_name if def.display_name != "" else def.id
	_meta_lbl.text = "%s  -  %s" % [def.author, def.timestamp]
	_text_lbl.text = def.body
	if world != null and world.story != null and not world.story.is_log_read(get_local_key(), log_id):
		world.story.request_mark_read(log_id)
