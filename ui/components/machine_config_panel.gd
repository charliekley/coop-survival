class_name MachineConfigPanel
extends VBoxContainer
## The settings part of the machine screen for configurable machines: the assembler's recipe, a
## transfer link's two ends and item filter, the auto sorter's crate filters. Changes go to the host
## with PowerService.request_configure; the panel shows the replicated settings.

const NONE_TEXT := "(none)"
const ANY_ITEM_TEXT := "Any item"
const UNUSED_TEXT := "Not used"
const EVERYTHING_ELSE_TEXT := "Everything else"
const OPTION_WIDTH := 260.0

var world: World
var _machine: Machine
## OptionButton -> Array of values (index = item index).
var _values: Dictionary = {}


func setup(p_world: World) -> void:
	world = p_world


## Rebuilds the panel for `node` (hidden for machines without settings).
func show_machine(node: Node) -> void:
	UiStyle.clear_children(self)
	_values.clear()
	_machine = node as Machine
	visible = _machine != null and _machine.is_configurable()
	if not visible:
		return
	if _machine is AssemblerMachine:
		_build_assembler(_machine as AssemblerMachine)
	elif _machine is TransferLinkMachine:
		_build_link(_machine as TransferLinkMachine)
	elif _machine is SorterMachine:
		_build_sorter(_machine as SorterMachine)


func _local_key() -> String:
	var p := world.get_local_player() if world != null else null
	return p.player_key if p != null else ""


func _option(values: Array, labels: PackedStringArray, selected: Variant) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size.x = OPTION_WIDTH
	ob.focus_mode = Control.FOCUS_NONE
	for i in labels.size():
		ob.add_item(labels[i], i)
	var idx := values.find(selected)
	ob.select(maxi(0, idx))
	_values[ob] = values
	return ob


func _value(ob: OptionButton) -> Variant:
	var values: Array = _values.get(ob, [])
	return values[ob.selected] if ob.selected >= 0 and ob.selected < values.size() else null


func _row(text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var l := UiStyle.label(text, UiStyle.VARIATION_DIM)
	l.custom_minimum_size.x = 120
	row.add_child(l)
	row.add_child(control)
	add_child(row)


func _machine_name(m: Machine) -> String:
	var d := m.global_position.distance_to(_machine.global_position)
	return "%s #%d (%.0f m)" % [m.machine_def.display_name, m.entity_id, d]


# --- assembler ---------------------------------------------------------------------------------------

func _build_assembler(a: AssemblerMachine) -> void:
	add_child(UiStyle.label("Recipe", UiStyle.VARIATION_HEADER))
	var values: Array = [""]
	var labels := PackedStringArray([NONE_TEXT])
	var stations := a.allowed_stations()
	for r: RecipeDef in PdaCatalog.known_recipes(world, _local_key()):
		if AssemblerMachine.can_assemble(stations, r):
			values.append(r.id)
			labels.append("%s  (%s)" % [r.display_name, UiStyle.format_items(r.inputs)])
	var ob := _option(values, labels, a.get_recipe_id())
	ob.name = "RecipeOption"
	ob.item_selected.connect(func(_i: int) -> void:
		world.power.request_configure(a.entity_id, {AssemblerMachine.RECIPE_KEY: str(_value(ob))}))
	_row("Makes", ob)
	var crates := a.get_linked_storage().size()
	add_child(UiStyle.label("Uses its input slots and %d storage crate%s nearby; output goes to the nearest crate." % [crates, "" if crates == 1 else "s"], UiStyle.VARIATION_DIM))


# --- transfer link -----------------------------------------------------------------------------------

func _build_link(l: TransferLinkMachine) -> void:
	add_child(UiStyle.label("Transfer", UiStyle.VARIATION_HEADER))
	var values: Array = [0]
	var labels := PackedStringArray([NONE_TEXT])
	for m: Machine in l.get_candidates():
		values.append(m.entity_id)
		labels.append(_machine_name(m))
	var from := _option(values, labels, l.get_from_id())
	from.name = "FromOption"
	var to := _option(values, labels, l.get_to_id())
	to.name = "ToOption"
	var item_values: Array = [""]
	var item_labels := PackedStringArray([ANY_ITEM_TEXT])
	for id: String in _sorted_item_ids():
		item_values.append(id)
		item_labels.append(UiStyle.item_name(id))
	var item := _option(item_values, item_labels, l.get_item_filter())
	item.name = "ItemOption"
	var send := func(_i: int) -> void:
		world.power.request_configure(l.entity_id, {
			TransferLinkMachine.FROM_KEY: int(_value(from)), TransferLinkMachine.TO_KEY: int(_value(to)),
			TransferLinkMachine.ITEM_KEY: str(_value(item))})
	for ob: OptionButton in [from, to, item]:
		ob.item_selected.connect(send)
	_row("From", from)
	_row("To", to)
	_row("Only", item)


# --- sorter -------------------------------------------------------------------------------------------

func _build_sorter(s: SorterMachine) -> void:
	add_child(UiStyle.label("Crate filters", UiStyle.VARIATION_HEADER))
	var current: Dictionary = {}
	for r: Variant in s.get_rules():
		current[int((r as Dictionary)["crate"])] = str((r as Dictionary)["filter"])
	var values: Array = ["", SorterMachine.ANY]
	var labels := PackedStringArray([UNUSED_TEXT, EVERYTHING_ELSE_TEXT])
	for cat: int in PdaCatalog.CATEGORY_ORDER:
		values.append(SorterMachine.CATEGORY_PREFIX + str(cat))
		labels.append("All " + PdaCatalog.category_name(cat).to_lower())
	for id: String in _sorted_item_ids():
		values.append(id)
		labels.append(UiStyle.item_name(id))
	var crates := s.get_crates()
	var options: Array[OptionButton] = []
	var max_rules := int(s.machine_def.params.get("max_rules", 0))
	for m: Machine in crates.slice(0, max_rules):
		var ob := _option(values, labels, current.get(m.entity_id, ""))
		ob.set_meta("crate", m.entity_id)
		options.append(ob)
		_row(_machine_name(m), ob)
	var send := func(_i: int) -> void:
		var rules: Array = []
		for ob: OptionButton in options:
			var f := str(_value(ob))
			if f != "":
				rules.append({"crate": int(ob.get_meta("crate")), "filter": f})
		world.power.request_configure(s.entity_id, {SorterMachine.RULES_KEY: rules})
	for ob: OptionButton in options:
		ob.item_selected.connect(send)
	if crates.is_empty():
		add_child(UiStyle.label("Build storage crates within %.0f m to sort into." % s.get_reach(), UiStyle.VARIATION_WARN))


static func _sorted_item_ids() -> Array:
	var ids: Array = Content.items.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return UiStyle.item_name(a) < UiStyle.item_name(b))
	return ids
