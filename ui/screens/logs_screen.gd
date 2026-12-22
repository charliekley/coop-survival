class_name LogsScreen
extends UiScreen
## Data logs (L): collected logs grouped by arc and ordered, with a reader pane.
## Opened with {"log_id"} to jump straight to one log.

var _list: VBoxContainer
var _title_lbl: Label
var _meta_lbl: Label
var _text_lbl: RichTextLabel
var _selected: String = ""
var _decision: VBoxContainer
var _pending := ""
const CHOICES := {
	StoryService.LIFT: ["Lift the crew", "Bring all 22 up. The nursery floods and the pumps stop for good. Tanks last twice as long."],
	StoryService.GARDEN: ["Keep the pumps on", "Keep the nursery alive. The crew stays below and sends up what it can. Food and water last longer."],
	StoryService.RETURN: ["Run the second car", "Bring the crew home and save the nursery. Keep both benefits and a working car."],
}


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
	_decision = VBoxContainer.new()
	rv.add_child(_decision)
	if world != null and world.story != null:
		world.story.evidence_changed.connect(_new_clue)


func _on_open(p_data: Dictionary) -> void:
	_pending = ""
	_selected = str(p_data.get("log_id", _selected))
	if world != null and world.story != null and world.story.route == "" and world.story.has_log(get_local_key(), StoryService.ANSWER) and not p_data.has("log_id"):
		_selected = StoryService.ANSWER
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
	_pending = ""
	_refresh_decision()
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


func _new_clue() -> void:
	if is_visible_in_tree() and _selected == StoryService.ANSWER:
		_refresh_decision.call_deferred()


func _refresh_decision() -> void:
	UiStyle.clear_children(_decision)
	_decision.visible = false
	if _selected != StoryService.ANSWER or world == null or world.story == null:
		return
	var story := world.story
	if not story.has_log(get_local_key(), StoryService.ANSWER) or story.route != "":
		return
	_decision.visible = true
	if not story.is_server():
		_decision.add_child(UiStyle.label("Waiting for the host's reply.", UiStyle.VARIATION_DIM))
		return
	var line := UiStyle.label("", UiStyle.VARIATION_SMALL)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = 440.0
	_decision.add_child(line)
	var row := HBoxContainer.new()
	_decision.add_child(row)
	if _pending != "":
		line.text = str(CHOICES[_pending][1]) + " This choice is permanent for this world."
		var send := UiStyle.button("Confirm reply", &"AccentButton")
		var back := UiStyle.button("Back")
		row.add_child(send)
		row.add_child(back)
		send.pressed.connect(func() -> void:
			var selected := _pending
			if story.choose_route(selected):
				_selected = selected
				refresh())
		back.pressed.connect(_preview.bind(""))
		return
	var missing := PackedStringArray()
	for id: String in StoryService.EVIDENCE:
		if not story.crew_found(id):
			missing.append(StoryService.EVIDENCE[id])
	line.text = "Second car ready" if missing.is_empty() else "Missing records   /   " + " · ".join(missing)
	for id: String in StoryService.ROUTES:
		var b := UiStyle.button(str(CHOICES[id][0]))
		b.disabled = id == StoryService.RETURN and not missing.is_empty()
		b.tooltip_text = str(CHOICES[id][1])
		b.pressed.connect(_preview.bind(id))
		row.add_child(b)


func _preview(id: String) -> void:
	_pending = id
	_refresh_decision()
