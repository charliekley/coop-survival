class_name ModScreen
extends UiScreen
const GROUPS := {
	"Salvage":["repair","strip","rebuild"],
	"Upgrade":["lens","drive","lung"],
	"Reset":["unlens","undrive","unlung"]
}
const NOTES := {
	"repair":"A sealed reserve adds 25 oxygen capacity. Keep it or upgrade it for a specific expedition.",
	"strip":"Recover the winding and casing. This consumes the damaged relay.",
	"rebuild":"No hull debris left? Assemble a replacement core, then restore its wiring.",
	"lens":"Scan wrecks and wildlife in 35% less time. You still need a handheld scanner.",
	"drive":"Mining drills deliver 3 points per hit instead of 2. A six-point seam takes two hits.",
	"lung":"Filters out 85% of the extra oxygen drain in thin air. Your normal drain still applies."
}
var _group := "Salvage"
var _job := "repair"
var _tabs: HBoxContainer
var _list: VBoxContainer
var _info: VBoxContainer
var _state: Label
var _action: Button
var _last := ""
var _wait := 0.0


func _init() -> void:
	screen_id = "mod_bench"
	title = "Modification Bench"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_tabs = HBoxContainer.new()
	body.add_child(_tabs)
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation",22)
	body.add_child(row)
	_list = VBoxContainer.new()
	_list.custom_minimum_size.x = 264
	_list.add_theme_constant_override("separation",8)
	row.add_child(_list)
	row.add_child(VSeparator.new())
	_info = VBoxContainer.new()
	_info.size_flags_horizontal = SIZE_EXPAND_FILL
	_info.add_theme_constant_override("separation",10)
	row.add_child(_info)
	body.add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	body.add_child(foot)
	_state = UiStyle.label("")
	_state.size_flags_horizontal = SIZE_EXPAND_FILL
	foot.add_child(_state)
	_action = UiStyle.button("")
	_action.custom_minimum_size = Vector2(245,46)
	_action.pressed.connect(_submit)
	foot.add_child(_action)
	set_process(false)


func _on_open(_request: Dictionary) -> void:
	_wait = 0.0
	_select(_group,_job)
	set_process(true)


func _on_close() -> void:
	set_process(false)


func _station() -> ModBench:
	return world.power.get_machine(int(data.get("bench",-1))) as ModBench


func _signature() -> String:
	var m := _station()
	var inv := world.inventory.get_local_inventory()
	var eq := world.inventory.get_inventory(InventoryService.equip_inv_id(get_local_key()))
	return str(m != null and m.powered,inv.slots if inv else [],eq.slots if eq else [])


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 0.2
	var m := _station()
	var p := world.get_local_player()
	if not m or not p or p.global_position.distance_to(m.global_position) > world.power.config.configure_range:
		close_requested.emit()
	elif _signature() != _last:
		_refresh()


func _select(group: String, job: String) -> void:
	_group = group
	_job = job
	_refresh()


func _icon(id: String) -> Texture2D:
	return load(Content.get_item(id).icon_path) as Texture2D


func _picture(id: String, side: int) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = _icon(id)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2(side,side)
	return pic


func _refresh() -> void:
	_last = _signature()
	for section: Control in [_tabs,_list,_info]:
		UiStyle.clear_children(section)
	for group: String in GROUPS:
		var tab := UiStyle.button(group)
		tab.toggle_mode = true
		tab.button_pressed = group == _group
		tab.pressed.connect(_select.bind(group,GROUPS[group][0]))
		_tabs.add_child(tab)
	_tabs.add_child(UiStyle.spacer())
	var eq := world.inventory.get_inventory(InventoryService.equip_inv_id(get_local_key()))
	var slot := eq.get_slot(InventoryService.EQUIP_SLOTS.find("module")) if eq else {}
	_tabs.add_child(UiStyle.label("Module   /   "+(UiStyle.item_name(slot.id) if not slot.is_empty() else "Empty"),UiStyle.VARIATION_DIM))
	var inv := world.inventory.get_local_inventory()
	var lab := _station()
	var online := lab != null and lab.powered
	for key: String in GROUPS[_group]:
		var entry: Array = ModBench.JOBS[key]
		var button := UiStyle.button(entry[0])
		button.custom_minimum_size.y = 72
		button.icon = _icon(entry[1].keys()[0] if _group == "Reset" else entry[2].keys()[0])
		button.add_theme_constant_override("icon_max_width",50)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.button_pressed = key == _job
		button.pressed.connect(_select.bind(_group,key))
		_list.add_child(button)
	_list.add_child(UiStyle.spacer())
	var tip := UiStyle.label("Hull debris sometimes contains a damaged relay." if _group == "Salvage" else "Move equipped modules into your pack before refitting.",UiStyle.VARIATION_DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(tip)
	var spec: Array = ModBench.JOBS[_job]
	var result := HBoxContainer.new()
	result.add_theme_constant_override("separation",16)
	_info.add_child(result)
	for id: String in spec[2]:
		result.add_child(_picture(id,80))
	var heading := UiStyle.label(UiStyle.format_items(spec[2]),UiStyle.VARIATION_HEADER)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	result.add_child(heading)
	var note := UiStyle.label(NOTES.get(_job,"Restore the base module and its 25 oxygen capacity. Upgrade materials are lost."))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.add_child(note)
	_info.add_child(HSeparator.new())
	var labels := HBoxContainer.new()
	labels.add_child(UiStyle.label("BACKPACK",UiStyle.VARIATION_DIM))
	labels.add_child(UiStyle.spacer())
	labels.add_child(UiStyle.label("ON HAND  /  NEEDED",UiStyle.VARIATION_DIM))
	_info.add_child(labels)
	for id: String in spec[1]:
		var cost := HBoxContainer.new()
		_info.add_child(cost)
		cost.add_child(_picture(id,36))
		cost.add_theme_constant_override("separation",10)
		var item := UiStyle.label(UiStyle.item_name(id))
		item.mouse_filter = Control.MOUSE_FILTER_STOP
		item.tooltip_text = Content.get_item(id).description
		item.size_flags_horizontal = SIZE_EXPAND_FILL
		cost.add_child(item)
		var have := inv.count_of(id) if inv else 0
		var need := int(spec[1][id])
		var amount := UiStyle.label("%d  /  %d" % [have,need])
		amount.modulate = UiStyle.COLOR_TEAL if have >= need else UiStyle.COLOR_AMBER
		cost.add_child(amount)
	var problem := ModBench.reason(inv,_job) if online else "Requires power"
	_state.text = "8 W   /   " + ("Ready" if problem == "" else problem)
	_state.modulate = UiStyle.COLOR_TEAL if problem == "" else UiStyle.COLOR_AMBER
	_action.text = "Build " + str(spec[0]) if _group == "Upgrade" else str(spec[0])
	_action.disabled = problem != ""


func _submit() -> void:
	if not _action.disabled:
		world.power.request_configure(int(data.bench),{"job":_job})
		_refresh()
