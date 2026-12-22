class_name GeneticsScreen
extends UiScreen
## Genetics Lab: pick two parents, read the odds per trait, grow two seedlings. Clicking a plant sample
## that is still unknown offers to study it instead. All rules live in GeneticsLab / SeedGenes; this
## screen asks them, so what it shows is what the host rolls.

const GRID_COLUMNS := 2
const GRID_ROWS := 7
const CARD_SIZE := Vector2(300, 78)
const LABEL_WIDTH := 96.0
const ODDS_WIDTH := 176.0
const PERCENT := 100.0
const SAMPLE_TEXT := "Teaches %s, up to level %d"

var _lab: GeneticsLab
var _a := ""
var _b := ""
var _study := ""
var _seen_settings := ""
var _seen_powered := false

var _grid: StockGrid
var _empty: Label
var _cards: Array[Button] = []
var _card_icons: Array[ItemIconView] = []
var _card_names: Array[Label] = []
var _card_notes: Array[Label] = []
var _rows: Array[Dictionary] = []
var _hint: Label
var _action: Button
var _cancel: Button
var _bar: ProgressBar
var _status: Label
var _out_icon: ItemIconView
var _out_text: Label
var _out_traits: Label
var _collect: Button
var _result: Label


func _init() -> void:
	screen_id = "genetics"
	title = "Genetics Lab"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	var left := VBoxContainer.new()
	row.add_child(left)
	left.add_child(UiStyle.label("Seeds and samples you carry", UiStyle.VARIATION_DIM))
	var holder := Control.new()
	left.add_child(holder)
	_grid = StockGrid.new(GRID_COLUMNS, GRID_ROWS)
	_grid.picked.connect(_pick)
	holder.add_child(_grid)
	holder.custom_minimum_size = _grid.get_combined_minimum_size()
	_empty = UiStyle.label("Nothing to work with.\nCarry seeds, spore sacs, plant fiber, water bulbs or lumen caps.", UiStyle.VARIATION_DIM)
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_empty)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 9)
	row.add_child(right)
	var cards := HBoxContainer.new()
	right.add_child(cards)
	cards.add_child(_make_card(0))
	var cross := UiStyle.label("×", UiStyle.VARIATION_HEADER)
	cards.add_child(cross)
	cards.add_child(_make_card(1))
	_build_odds(right)
	_hint = UiStyle.label("", UiStyle.VARIATION_DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override(&"font_size", 15)
	_hint.custom_minimum_size = Vector2(1, 44)
	right.add_child(_hint)
	var line := HBoxContainer.new()
	right.add_child(line)
	_action = UiStyle.button("", &"AccentButton")
	_action.custom_minimum_size.y = 42
	_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action.pressed.connect(_on_action)
	line.add_child(_action)
	_cancel = UiStyle.button("Cancel job")
	_cancel.tooltip_text = "Stops the job and returns what it was given"
	_cancel.pressed.connect(_send.bind({"action": "cancel"}))
	line.add_child(_cancel)
	_status = UiStyle.label("")
	right.add_child(_status)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 12
	_bar.max_value = 1.0
	_bar.show_percentage = false
	right.add_child(_bar)
	_build_output(right)
	_result = UiStyle.label("", UiStyle.VARIATION_WARN)
	body.add_child(_result)
	set_process(false)


func _make_card(index: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = CARD_SIZE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_clear_card.bind(index))
	b.clip_contents = true
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 10)
	b.add_child(row)
	var icon := ItemIconView.new()
	icon.custom_minimum_size = Vector2(56, 56)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override(&"separation", 0)
	row.add_child(text)
	var name_label := UiStyle.label("")
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name_label)
	var note := UiStyle.label("", UiStyle.VARIATION_SMALL)
	note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(note)
	_cards.append(b)
	_card_icons.append(icon)
	_card_names.append(name_label)
	_card_notes.append(note)
	return b


## One row per trait: name, both parents' levels, the possible outcomes and what the best one does.
func _build_odds(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InnerPanel"
	parent.add_child(panel)
	var table := GridContainer.new()
	table.columns = 5
	table.add_theme_constant_override(&"h_separation", 14)
	table.add_theme_constant_override(&"v_separation", 7)
	panel.add_child(table)
	for head: String in ["Trait", "A", "B", "Seedling odds", "At best"]:
		table.add_child(UiStyle.label(head, UiStyle.VARIATION_DIM))
	for i in SeedGenes.TRAIT_COUNT:
		var trait_name := UiStyle.label(SeedGenes.NAMES[i])
		trait_name.custom_minimum_size.x = LABEL_WIDTH
		table.add_child(trait_name)
		var pa := TraitPips.new()
		var pb := TraitPips.new()
		table.add_child(pa)
		table.add_child(pb)
		var odds := UiStyle.label("")
		odds.custom_minimum_size.x = ODDS_WIDTH
		table.add_child(odds)
		var gain := UiStyle.label("", UiStyle.VARIATION_SMALL)
		gain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gain.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		gain.mouse_filter = Control.MOUSE_FILTER_STOP
		table.add_child(gain)
		_rows.append({"a": pa, "b": pb, "odds": odds, "gain": gain})


func _build_output(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	parent.add_child(row)
	_out_icon = ItemIconView.new()
	_out_icon.custom_minimum_size = Vector2(44, 44)
	row.add_child(_out_icon)
	_out_text = UiStyle.label("")
	_out_traits = UiStyle.label("", UiStyle.VARIATION_SMALL)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override(&"separation", -2)
	text.add_child(_out_text)
	text.add_child(_out_traits)
	row.add_child(text)
	_collect = UiStyle.button("Collect seeds")
	_collect.pressed.connect(_send.bind({"action": "collect"}))
	row.add_child(_collect)


# --- Open / close ---------------------------------------------------------------------------------------

func _on_open(args: Dictionary) -> void:
	_lab = world.power.get_machine(int(args.get("lab", 0))) as GeneticsLab
	_a = ""
	_b = ""
	_study = ""
	_result.text = ""
	if is_instance_valid(_lab):
		_lab.refused.connect(_on_refused)
	world.inventory.inventory_changed.connect(_on_inventory_changed)
	_refresh()
	set_process(true)


func _on_close() -> void:
	set_process(false)
	if is_instance_valid(_lab):
		if _lab.refused.is_connected(_on_refused):
			_lab.refused.disconnect(_on_refused)
		world.inventory.request_close(_lab.get_output_inventory_id())
	if world.inventory.inventory_changed.is_connected(_on_inventory_changed):
		world.inventory.inventory_changed.disconnect(_on_inventory_changed)
	_lab = null


func _in_range() -> bool:
	var p := world.get_local_player()
	return is_instance_valid(_lab) and p != null \
		and p.global_position.distance_to(_lab.global_position) <= world.power.config.configure_range


func _process(_delta: float) -> void:
	if not _in_range():
		close_requested.emit()
		return
	if _lab.settings_text != _seen_settings or _lab.powered != _seen_powered:
		_refresh()
	_bar.value = _lab.progress
	if _status.text != _lab.status_text:
		_status.text = _lab.status_text


func _send(request: Dictionary) -> void:
	_result.text = ""
	if _in_range():
		world.power.request_configure(_lab.entity_id, request)


func _on_refused(reason: String) -> void:
	_result.text = reason


func _on_inventory_changed(id: String) -> void:
	if is_instance_valid(_lab) and (id == InventoryService.player_inv_id(get_local_key()) or id == _lab.get_output_inventory_id()):
		_refresh()


# --- Choosing -------------------------------------------------------------------------------------------

## A seed fills A, then B; a seed of another plant starts over. A known sample is a parent B, an unknown
## one is offered for study.
func _pick(item_id: String) -> void:
	_study = ""
	if not is_instance_valid(_lab):
		return
	if _lab.sample_trait(item_id) >= 0:
		if _lab.get_studied().has(item_id):
			_b = item_id
		else:
			_study = item_id
	elif _a == "" or SeedGenes.base_id(_a) != SeedGenes.base_id(item_id):
		_a = item_id
		if _lab.sample_trait(_b) < 0:
			_b = ""
	else:
		_b = item_id
	_result.text = ""
	_refresh()


func _clear_card(index: int) -> void:
	Sfx.play_ui(get_window(), UiStyle.CLICK_SOUND)
	if _study != "":
		_study = ""
	elif index == 0:
		_a = ""
	else:
		_b = ""
	_refresh()


func _job() -> Dictionary:
	if _study != "":
		return {"action": GeneticsLab.STUDY, "kind": GeneticsLab.STUDY, "a": _study, "b": ""}
	return {"action": GeneticsLab.CROSS, "kind": GeneticsLab.CROSS, "a": _a, "b": _b}


func _on_action() -> void:
	_send(_job())


# --- Drawing --------------------------------------------------------------------------------------------

## Seeds first (best line first), then samples: [[item, count], ...].
func _carried() -> Array:
	var pack := world.inventory.get_local_inventory()
	if pack == null:
		return []
	var counts := pack.to_counts()
	var keyed: Array = []
	for id: String in counts:
		if SeedGenes.crop_of(id) != null:
			keyed.append([0, Content.item_name(SeedGenes.base_id(id)), -SeedGenes.rank(id), id])
		elif _lab.sample_trait(id) >= 0:
			keyed.append([1, Content.item_name(id), 0, id])
	keyed.sort()
	var out: Array = []
	for k: Array in keyed:
		out.append([k[3], counts[k[3]]])
	return out


func _refresh() -> void:
	if not is_instance_valid(_lab):
		return
	_seen_settings = _lab.settings_text
	_seen_powered = _lab.powered
	var pack := world.inventory.get_local_inventory()
	if _study != "" and _lab.get_studied().has(_study):
		# Just learned: use it as the second parent straight away.
		_b = _study
		_study = ""
	var entries := _carried()
	_grid.set_entries(entries, "")
	_empty.visible = entries.is_empty()
	var job := _job()
	var busy := not _lab.get_job().is_empty()
	_show_card(0, _study if _study != "" else _a, "Parent A", "Pick a seed on the left")
	_show_card(1, "" if _study != "" else _b, "Parent B", "Nothing else needed" if _study != "" else "Same plant, or a studied sample")
	_show_odds()
	var problem := _lab.problem_with(job, pack)
	if busy:
		problem = "The lab is busy"
	elif not _lab.powered:
		problem = "No power"
	var verb := "Study sample" if _study != "" else "Cross"
	_action.text = "%s   ·   uses %s" % [verb, UiStyle.format_items(_lab.job_cost(job))] if problem == "" else problem
	_action.disabled = problem != ""
	_cancel.visible = busy
	_hint.text = _hint_text()
	_show_output()


func _hint_text() -> String:
	if _study != "":
		return "Study it once to learn what it can teach. Every crew member can use the result at this lab."
	if _a != "" and _b != "":
		return "Parents stay in your backpack. The lab grows %d matching seedlings, and each trait rolls on its own." % int(_lab.machine_def.params["seeds"])
	return "Samples lift one trait of a seed. Crossing two seeds can combine their best traits, and is the only way to level %d." % SeedGenes.MAX_LEVEL


func _show_card(index: int, item_id: String, heading: String, idle: String) -> void:
	_card_icons[index].set_item(item_id)
	_card_names[index].text = heading if item_id == "" else Content.item_name(item_id)
	var note := idle
	if item_id != "":
		var taught := _lab.sample_trait(item_id)
		if taught >= 0:
			note = SAMPLE_TEXT % [SeedGenes.NAMES[taught].to_lower(), SeedGenes.SAMPLE_CAP] if _lab.get_studied().has(item_id) else "Unknown sample"
		else:
			note = "Bred line" if SeedGenes.is_bred(item_id) else "Wild seed"
	_card_notes[index].text = note
	_cards[index].tooltip_text = "" if item_id == "" else "Click to remove"


func _show_odds() -> void:
	var table := _lab.odds_for(_a, _b) if _study == "" else []
	var la := SeedGenes.levels(_a)
	var lb := SeedGenes.levels(_b)
	var taught := _lab.sample_trait(_b)
	for i in SeedGenes.TRAIT_COUNT:
		var row := _rows[i]
		(row["a"] as TraitPips).set_level(la[i] if _study == "" else 0)
		(row["b"] as TraitPips).set_level(SeedGenes.SAMPLE_CAP if taught == i else lb[i], UiStyle.COLOR_AMBER if taught == i else UiStyle.COLOR_TEAL)
		var odds := row["odds"] as Label
		var gain := row["gain"] as Label
		if table.is_empty():
			odds.text = "-"
			gain.text = ""
			continue
		odds.text = odds_text(table[i])
		var best := int(table[i][0][0])
		gain.text = SeedGenes.short_effect(_a, i, best) if best > 0 else ""
		gain.tooltip_text = "At level %d: %s" % [best, SeedGenes.effect(_a, i, best)] if best > 0 else ""


## "65% level 2 / 35% level 1".
static func odds_text(outcomes: Array) -> String:
	if outcomes.size() == 1:
		return "stays level %d" % outcomes[0][0]
	return "%d%% level %d  /  %d%% level %d" % [roundi(outcomes[0][1] * PERCENT), outcomes[0][0], roundi(outcomes[1][1] * PERCENT), outcomes[1][0]]


func _show_output() -> void:
	var out := world.inventory.get_inventory(_lab.get_output_inventory_id())
	var id := ""
	var count := 0
	if out != null:
		for i in out.size():
			var s := out.get_slot(i)
			if not s.is_empty():
				id = str(s["id"]) if id == "" else id
				count += int(s["count"])
	_collect.disabled = count == 0
	var shown := id if id != "" else _lab.get_last_result()
	SeedGenes.ensure(shown)
	_out_icon.set_item(shown)
	_out_icon.visible = shown != ""
	_out_icon.modulate.a = 1.0 if count > 0 else 0.45
	_out_traits.visible = shown != ""
	_out_traits.text = "   ".join(trait_list(shown)) if SeedGenes.is_bred(shown) else "No traits"
	if count > 0:
		_out_text.text = "%d × %s" % [count, Content.item_name(id)]
	elif shown != "":
		_out_text.text = "Last result: %s" % Content.item_name(shown)
	else:
		_out_text.text = "Finished seeds appear here"


## ["Yield 2", "Growth 1"] for the traits a seed has.
static func trait_list(item_id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var l := SeedGenes.levels(item_id)
	for i in SeedGenes.TRAIT_COUNT:
		if l[i] > 0:
			out.append("%s %d" % [SeedGenes.NAMES[i], l[i]])
	return out
