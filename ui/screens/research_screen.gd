class_name ResearchScreen
extends UiScreen
## Browse discoveries from the suit or analyze samples in a powered lab.
const SECTIONS := ["Survival", "Industry", "Advanced", "Relics", "Studies"]
const PAGE := 4
var selected := "bp_fabricator"
var offset := 0
var _tabs: HBoxContainer
var _nodes: VBoxContainer
var _source: VBoxContainer
var _results: VBoxContainer
var _details: Label
var _link: Button
var _related := ""
var _edge: Control
var _last_state := ""
var _elapsed := 0.0


func _init() -> void:
	screen_id = "research"
	title = "Research"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_tabs = HBoxContainer.new()
	body.add_child(_tabs)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",12)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(row)
	_nodes = _column(row,234)
	_source = _column(row,288)
	_edge = Control.new()
	_edge.custom_minimum_size.x = 22
	_edge.draw.connect(_branches)
	row.add_child(_edge)
	_results = _column(row,324)
	_results.sort_children.connect(_edge.queue_redraw)
	_edge.resized.connect(_edge.queue_redraw)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	_details = UiStyle.label("",UiStyle.VARIATION_DIM)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.custom_minimum_size.y = 48
	_details.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(_details)
	_link = UiStyle.button("")
	_link.pressed.connect(func() -> void: _go(_related))
	footer.add_child(_link)
	set_process(false)


func _branches() -> void:
	var mid := Vector2(10,_edge.size.y*.5)
	_edge.draw_line(Vector2(0,mid.y),mid,UiStyle.COLOR_TEAL,2)
	for i in range(1,_results.get_child_count()):
		var control := _results.get_child(i) as Control
		var y := control.position.y+control.size.y*.5
		_edge.draw_polyline(PackedVector2Array([mid,Vector2(10,y),Vector2(22,y)]),UiStyle.COLOR_TEAL,2)
		_edge.draw_circle(Vector2(20,y),3,UiStyle.COLOR_TEAL)


func _column(row: HBoxContainer, width: float) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = width
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation",8)
	row.add_child(col)
	return col


func _on_open(p_data: Dictionary) -> void:
	if p_data.has("terminal"):
		selected = "bp_shell_filter"
		for id: String in ResearchTerminal.SAMPLES:
			if not world.unlocks.is_blueprint_unlocked(get_local_key(),id):
				selected = id
				if _count(id) > 0:
					break
	offset = 0
	refresh()
	set_process(true)


func _on_close() -> void:
	set_process(false)


func _terminal() -> ResearchTerminal:
	return world.power.get_machine(int(data.terminal)) as ResearchTerminal if data.has("terminal") else null


func _count(id: String) -> int:
	var pack := world.inventory.get_local_inventory()
	return pack.count_of(ResearchTerminal.SAMPLES[id]) if pack != null else 0


func _state() -> String:
	var lab := _terminal()
	var count := _count(selected) if ResearchTerminal.SAMPLES.has(selected) else 0
	return str(lab != null,"/",lab != null and lab.powered,"/",count,"/",world.unlocks.get_unlocked_blueprints(get_local_key()).size())


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= .35:
		_elapsed = 0
		if _state() != _last_state:
			refresh()


func get_status(bp: BlueprintDef) -> Dictionary:
	var status := world.unlocks.get_blueprint_status(get_local_key(),bp.id)
	var scans: Array[Dictionary] = []
	for source: Dictionary in status.sources:
		scans.append({"name":source.name,"have":source.scanned,"need":source.required})
	return {"unlocked":status.unlocked,"scans":scans}


func _go(id: String, start := 0) -> void:
	selected = id
	offset = start
	refresh()


func _tier(tier: int) -> void:
	for bp: BlueprintDef in Content.blueprints.values():
		if bp.tier == tier:
			_go(bp.id)
			return


func outputs_for(bp: BlueprintDef) -> Array[Resource]:
	var outputs: Array[Resource] = []
	for piece: BuildPieceDef in Content.build_pieces.values():
		if piece.buildable and _belongs(piece.requires_blueprint,bp.id):
			outputs.append(piece)
	for recipe: RecipeDef in Content.recipes.values():
		if _belongs(recipe.requires_blueprint,bp.id):
			outputs.append(recipe)
	return outputs


func _belongs(gate: String, id: String) -> bool:
	return gate == id or (gate == "" and id == "bp_survival_basics")


func refresh() -> void:
	_last_state = _state()
	for col: Container in [_tabs,_nodes,_source,_results]:
		UiStyle.clear_children(col)
	var focus := Content.get_blueprint(selected)
	var done := 0
	_nodes.add_child(UiStyle.label("BLUEPRINTS",UiStyle.VARIATION_DIM))
	for i in SECTIONS.size():
		var tab := UiStyle.button(SECTIONS[i])
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tab.pressed.connect(_tier.bind(i+1))
		tab.toggle_mode = true
		tab.button_pressed = i+1 == focus.tier
		_tabs.add_child(tab)
	for bp: BlueprintDef in Content.blueprints.values():
		var known := world.unlocks.is_blueprint_unlocked(get_local_key(),bp.id)
		done += int(known)
		if bp.tier != focus.tier:
			continue
		var node := UiStyle.button(("●   " if known else "○   ") + bp.display_name)
		node.alignment = HORIZONTAL_ALIGNMENT_LEFT
		node.toggle_mode = true
		node.button_pressed = bp == focus
		node.custom_minimum_size.y = 44
		if known:
			node.add_theme_color_override("font_color",UiStyle.COLOR_TEAL)
		node.pressed.connect(_go.bind(bp.id))
		_nodes.add_child(node)
	_title_label.text = ("Research Terminal" if data.has("terminal") else title) + "     /     %d of %d" % [done,Content.blueprints.size()]
	_discovery(focus)
	var results := outputs_for(focus)
	var head := HBoxContainer.new()
	_results.add_child(head)
	head.add_child(UiStyle.label("UNLOCKS    %d" % results.size(),UiStyle.VARIATION_DIM))
	head.add_child(UiStyle.spacer())
	if results.size() > PAGE:
		for step: int in [-PAGE,PAGE]:
			var arrow := UiStyle.button("‹" if step < 0 else "›")
			arrow.disabled = offset+step < 0 or offset+step >= results.size()
			arrow.pressed.connect(_go.bind(selected,offset+step))
			head.add_child(arrow)
	_inspect("","")
	for i in range(offset,mini(offset+PAGE,results.size())):
		_result(results[i])
	_edge.queue_redraw.call_deferred()


func _discovery(focus: BlueprintDef) -> void:
	var status := get_status(focus)
	_source.add_child(UiStyle.label("DISCOVERY",UiStyle.VARIATION_DIM))
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	_source.add_child(panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(box)
	box.add_child(UiStyle.label(focus.display_name,UiStyle.VARIATION_HEADER))
	if ResearchTerminal.SAMPLES.has(selected):
		_study(box,focus,status.unlocked)
		return
	for source: Dictionary in status.scans:
		_text(box,source.name)
		var bar := ProgressBar.new()
		bar.max_value = source.need
		bar.value = source.need if status.unlocked else source.have
		bar.show_percentage = false
		bar.custom_minimum_size.y = 9
		box.add_child(bar)
		if not status.unlocked:
			box.add_child(UiStyle.label("%d / %d scanned" % [source.have,source.need],UiStyle.VARIATION_WARN))
	if status.unlocked:
		box.add_child(UiStyle.label("Available",UiStyle.VARIATION_GOOD))
	_text(box,focus.description if status.unlocked else focus.hint)


func _text(box: VBoxContainer, value: String) -> void:
	var line := UiStyle.label(value)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(line)


func _study(box: VBoxContainer,bp: BlueprintDef,known: bool) -> void:
	var item: String = ResearchTerminal.SAMPLES[bp.id]
	var icon := ItemIconView.new()
	icon.set_item(item)
	icon.custom_minimum_size = Vector2(76,76)
	icon.size_flags_horizontal = SIZE_SHRINK_CENTER
	box.add_child(icon)
	_text(box,Content.item_name(item))
	if known:
		box.add_child(UiStyle.label("Analyzed",UiStyle.VARIATION_GOOD))
		_text(box,bp.description)
		return
	var lab := _terminal()
	if lab == null:
		_text(box,bp.hint)
		var link := UiStyle.button("Power Systems  ›")
		link.pressed.connect(_go.bind("bp_power"))
		box.add_child(link)
		return
	var count := _count(bp.id)
	_text(box,"%d in backpack" % count)
	var action := UiStyle.button("Analyze  × 1" if lab.powered else "Requires 10 W")
	action.disabled = not lab.powered or count < 1
	action.pressed.connect(_submit.bind(bp.id))
	box.add_child(action)


func _submit(bp: String) -> void:
	var lab := _terminal()
	if lab != null and lab.powered:
		world.power.request_configure(lab.entity_id,{"study":bp})
		refresh.call_deferred()


func _result(res: Resource) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	_results.add_child(panel)
	var row := HBoxContainer.new()
	panel.add_child(row)
	var caption := VBoxContainer.new()
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	var detail := ""
	var label := ""
	var station := "Build tool"
	var image: Control
	if res is BuildPieceDef:
		var piece := res as BuildPieceDef
		image = BuildMenuScreen.portrait(piece.id,50)
		label = piece.display_name
		detail = UiStyle.format_items(piece.cost)
	else:
		var recipe := res as RecipeDef
		var icon := ItemIconView.new()
		icon.set_item(PdaCatalog.output_id(recipe))
		image = icon
		label = UiStyle.format_items(recipe.outputs)
		station = PdaCatalog.station_name(recipe.station)
		detail = UiStyle.format_items(recipe.inputs)
	image.custom_minimum_size = Vector2(58,50)
	row.add_child(image)
	row.add_child(caption)
	_text(caption,label)
	caption.add_child(UiStyle.label(station,UiStyle.VARIATION_DIM))
	var info := label + "    /    " + detail
	var route := _route(res)
	if _results.get_child_count() == 2:
		_inspect(info,route)
	panel.mouse_entered.connect(_inspect.bind(info,route))
	panel.focus_mode = FOCUS_ALL
	panel.focus_entered.connect(_inspect.bind(info,route))


func _inspect(info: String, route: String) -> void:
	_details.text = info
	_related = route
	_link.visible = route != ""
	if _link.visible:
		_link.text = Content.get_blueprint(route).display_name + "  ›"


func _route(res: Resource) -> String:
	if res is RecipeDef:
		var station := (res as RecipeDef).station
		for piece: BuildPieceDef in Content.build_pieces.values():
			if not piece.buildable or piece.machine_id == "" or piece.requires_blueprint in ["",selected]:
				continue
			var machine := Content.get_machine(piece.machine_id)
			if machine.station == station and machine.behaviour != PdaCatalog.VEHICLE_BEHAVIOUR:
				return piece.requires_blueprint
	if res is BuildPieceDef:
		for input: String in (res as BuildPieceDef).cost:
			for r: RecipeDef in Content.recipes.values():
				if r.outputs.has(input) and not r.requires_blueprint in ["",selected] and not ResearchTerminal.SAMPLES.has(r.requires_blueprint):
					return r.requires_blueprint
	return ""
