extends UiScreen

const THEMES := {"Lagoon":"14375240e7bf1","Ember":"6b2920ffb8440","Glacier":"c7e0e72c6cad2","Orchid":"39284dff86991"}
const PAGE := 6
var _terminal: BaseConsole
var _weather := UiStyle.label("",UiStyle.VARIATION_DIM)
var _metrics: HBoxContainer
var _pages: HBoxContainer
var _paint: VBoxContainer
var _tabs: HBoxContainer
var _colors: Array[ColorPickerButton] = []
var _sheen := OptionButton.new()
var _preview := Control.new()
var _apply: Button
var _reset: Button
var _result: Label
var _clock := 0.0
var _info := {}
var _offset := [0,0]


func _init() -> void:
	screen_id = "base_console"
	title = "Base Console"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_tabs = HBoxContainer.new()
	body.add_child(_tabs)
	for text: String in ["Overview","Hull finishes"]:
		var b := UiStyle.button(text)
		b.toggle_mode = true
		b.pressed.connect(_switch.bind(text != "Overview"))
		_tabs.add_child(b)
	_metrics = HBoxContainer.new()
	body.add_child(_metrics)
	body.add_child(_weather)
	_pages = HBoxContainer.new()
	_pages.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(_pages)
	_paint = VBoxContainer.new()
	body.add_child(_paint)
	var row := HBoxContainer.new()
	_paint.add_child(row)
	var editor := _card(row)
	var presets := HBoxContainer.new()
	editor.add_child(presets)
	for key: String in THEMES:
		var b := UiStyle.button(key)
		b.pressed.connect(_preset.bind(THEMES[key]))
		presets.add_child(b)
	for text: String in ["Hull","Stripe","Surface"]:
		var line := HBoxContainer.new()
		editor.add_child(line)
		line.add_child(UiStyle.label(text))
		line.add_child(UiStyle.spacer())
		if text == "Surface":
			for value: String in StructurePiece.FINISH_NAMES:
				_sheen.add_item(value)
			_sheen.custom_minimum_size.x = 180
			_sheen.item_selected.connect(func(_i: int) -> void: _preview.queue_redraw())
			line.add_child(_sheen)
		else:
			var picker := ColorPickerButton.new()
			picker.edit_alpha = false
			picker.custom_minimum_size = Vector2(180,36)
			picker.color_changed.connect(func(_c: Color) -> void: _preview.queue_redraw())
			line.add_child(picker)
			_colors.append(picker)
	_preview.custom_minimum_size = Vector2(390,190)
	_preview.draw.connect(_draw_preview)
	_card(row).add_child(_preview)
	_preset(THEMES.Lagoon)
	var actions := HBoxContainer.new()
	_paint.add_child(actions)
	_result = UiStyle.label("",UiStyle.VARIATION_GOOD)
	actions.add_child(_result)
	actions.add_child(UiStyle.spacer())
	_reset = UiStyle.button("Restore factory finish")
	_reset.pressed.connect(_send.bind(true))
	actions.add_child(_reset)
	_apply = UiStyle.button("Apply finish")
	_apply.pressed.connect(_send.bind(false))
	actions.add_child(_apply)
	set_process(false)


func _draw_preview() -> void:
	var hull := _colors[0].color
	var stripe := _colors[1].color
	var width := _preview.size.x
	_preview.draw_rect(Rect2(0,0,width,186),Color("091927"))
	for i in 3:
		var x := 5.0+i*width/3.0
		var w := width/3.0-10.0
		_preview.draw_rect(Rect2(x,5,w,176),hull)
		_preview.draw_rect(Rect2(x,118,w,18),stripe)
		_preview.draw_rect(Rect2(x,157,w,24),hull.darkened(.26))
		for j in 4:
			_preview.draw_circle(Vector2(x+10+(w-20)*(j%2),16+130*floori(j/2.0)),3,Color("203040"))
		var shine := Color(1,1,1,.03+.09*_sheen.selected)
		_preview.draw_colored_polygon(PackedVector2Array([Vector2(x+5,107),Vector2(x+w-5,40),Vector2(x+w-5,8),Vector2(x+5,8)]),shine)


func _preset(code: String) -> void:
	_colors[0].color = Color(code.left(6))
	_colors[1].color = Color(code.substr(6,6))
	_sheen.select(int(code.right(1)))
	_preview.queue_redraw()


func _card(row: HBoxContainer) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	return box


func _switch(paint: bool) -> void:
	_pages.visible = not paint
	_paint.visible = paint
	for i in 2:
		_tabs.get_child(i).set_pressed_no_signal(i == int(paint))


func _on_open(args: Dictionary) -> void:
	_terminal = world.power.get_machine(int(args.get("terminal",0))) as BaseConsole
	_info = {}
	_weather.text = ""
	_offset = [0,0]
	_result.text = ""
	_apply.disabled = true
	_reset.disabled = true
	UiStyle.clear_children(_metrics)
	UiStyle.clear_children(_pages)
	_switch(false)
	if is_instance_valid(_terminal):
		_terminal.received.connect(_receive)
	_clock = 0
	set_process(true)


func _on_close() -> void:
	set_process(false)
	if is_instance_valid(_terminal) and _terminal.received.is_connected(_receive):
		_terminal.received.disconnect(_receive)
	_terminal = null


func _in_range() -> bool:
	var p := world.get_local_player()
	return is_instance_valid(_terminal) and p != null and p.global_position.distance_to(_terminal.global_position) <= world.power.config.configure_range


func _process(delta: float) -> void:
	if not _in_range():
		close_requested.emit()
		return
	_clock -= delta
	if _clock <= 0:
		_clock = 1.0
		world.power.request_configure(_terminal.entity_id, {"action":"survey"})


func _send(reset: bool) -> void:
	if not _in_range():
		return
	var code := "" if reset else _colors[0].color.to_html(false)+_colors[1].color.to_html(false)+str(_sheen.selected)
	world.power.request_configure(_terminal.entity_id, {"action":"paint","code":code})


func _receive(info: Dictionary) -> void:
	if info.painted >= 0:
		_result.text = "%d structures updated" % info.painted
	if _info == info:
		return
	_info = info
	UiStyle.clear_children(_metrics)
	var spare := float(info.produced)-float(info.consumed)
	var balance := "%+.0f W" % spare if info.produced > 0 or spare<0 else "Offline"
	if info.satisfied and spare<0:
		balance += " · Battery"
	_metric("GRID BALANCE", balance,info.satisfied)
	_weather.text = "Weather Station    /    "+info.weather if info.weather!="" else "No powered Weather Station linked"
	_metric("LOCAL AIR", "Breathable" if info.air else "Suit supply",info.air)
	_metric("EXPOSURE", "Sheltered" if info.roof else "Exposed",info.roof)
	_metric("STORM", "%d%%" % roundi(info.storm*100),info.storm < .2)
	_apply.disabled = info.pieces == 0
	_reset.disabled = _apply.disabled
	_apply.text = "Apply to %d of your pieces · 24 m" % info.pieces
	_lists()


func _metric(key: String, value: String, good: bool) -> void:
	var box := _card(_metrics)
	box.add_child(UiStyle.label(key,UiStyle.VARIATION_DIM))
	box.add_child(UiStyle.label(value,UiStyle.VARIATION_GOOD if good else UiStyle.VARIATION_WARN))


func _turn(which: int, step: int) -> void:
	_offset[which] += step*PAGE
	_lists()


func _lists() -> void:
	UiStyle.clear_children(_pages)
	var ids: Array = _info.stock.keys()
	ids.sort()
	for i in 2:
		var box := _card(_pages)
		box.custom_minimum_size.x = 418
		var count: int = _info.jobs.size() if i==0 else ids.size()
		var start := clampi(_offset[i],0,maxi(0,ceili(count/float(PAGE))-1)*PAGE)
		_offset[i] = start
		var top := HBoxContainer.new()
		box.add_child(top)
		top.add_child(UiStyle.label("Power network" if i==0 else "Storage · 24 m",UiStyle.VARIATION_TITLE))
		top.add_child(UiStyle.spacer())
		if count > PAGE:
			for step: int in [-1,1]:
				var b := UiStyle.button("‹" if step<0 else "›")
				b.disabled = start == 0 if step<0 else start+PAGE>=count
				b.pressed.connect(_turn.bind(i,step))
				top.add_child(b)
		var sub := "%.0f W generated   /   %.0f W requested" % [_info.produced,_info.consumed] if i==0 else "%d %s   /   %d of %d slots used" % [_info.crates,"crate" if _info.crates==1 else "crates",_info.occupied,_info.capacity]
		box.add_child(UiStyle.label(sub,UiStyle.VARIATION_DIM))
		box.add_child(HSeparator.new())
		if count == 0:
			box.add_child(UiStyle.label("No linked equipment" if i==0 else "No stored items",UiStyle.VARIATION_DIM))
		for j in range(start,mini(start+PAGE,count)):
			var row := HBoxContainer.new()
			box.add_child(row)
			if i==0:
				var job: Array = _info.jobs[j]
				row.add_child(UiStyle.label(job[0]))
				var status := UiStyle.label(str(job[1]),UiStyle.VARIATION_DIM)
				status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				status.size_flags_horizontal = SIZE_EXPAND_FILL
				status.tooltip_text = status.text
				row.add_child(status)
				if job[3]>0:
					row.add_child(UiStyle.label("%d%%" % int(job[3]*100)))
				row.add_child(UiStyle.label("%+.0f W" % job[2],UiStyle.VARIATION_GOOD if job[2]>=0 else UiStyle.VARIATION_WARN))
			else:
				row.add_child(UiStyle.label(UiStyle.item_name(ids[j])))
				row.add_child(UiStyle.spacer())
				row.add_child(UiStyle.label(str(_info.stock[ids[j]]),UiStyle.VARIATION_GOOD))
