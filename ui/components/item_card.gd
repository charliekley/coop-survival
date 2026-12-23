class_name ItemCard
extends VBoxContainer
## PDA detail card for one item: big picture, name, section, description, how to use it, and its
## numbers (damage, gather tier, what eating it does, what equipping it adds).

const PICTURE_SIZE := Vector2(112, 112)
const TEXT_WIDTH := 330.0
## ItemDef.consume_effects / stats keys -> readable names.
const EFFECT_NAMES: Dictionary = {
	"hunger": "Food", "thirst": "Water", "health": "Health", "oxygen": "Oxygen", "stamina": "Stamina",
	"well_fed_time": "Well fed (s)", "heat_guard": "Heat guard (s)",
}
const STAT_NAMES: Dictionary = {"o2_capacity": "Oxygen capacity", "heat_resist": "Heat shielding",
	"thin_air_resist": "Thin-air relief", "scan_reduction":"Scan time saved", "drill_boost":"Drill bonus", "thrust": "Thrust",
	"hush": "Quieter to stalkers"}
## Stats stored as 0..1 fractions, shown as percentages.
const PERCENT_STATS: PackedStringArray = ["heat_resist", "thin_air_resist", "scan_reduction", "hush"]
const PERCENT := 100.0

var _picture: ItemIconView
var _name: Label
var _section: Label
var _desc: Label
var _facts: Label
var _tradeoffs: GearTradeoffs
var _item_id: String = ""


func _init() -> void:
	add_theme_constant_override(&"separation", 6)
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 12)
	add_child(top)
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"InnerPanel"
	top.add_child(frame)
	_picture = ItemIconView.new()
	_picture.custom_minimum_size = PICTURE_SIZE
	frame.add_child(_picture)
	var head := VBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	_name = UiStyle.label("", UiStyle.VARIATION_HEADER)
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(_name)
	_section = UiStyle.label("", UiStyle.VARIATION_DIM)
	head.add_child(_section)
	_desc = _wrapping_label(&"")
	add_child(_desc)
	_facts = _wrapping_label(UiStyle.VARIATION_DIM)
	add_child(_facts)
	_tradeoffs = GearTradeoffs.new()
	add_child(_tradeoffs)


func _wrapping_label(variation: StringName) -> Label:
	var l := UiStyle.label("", variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = TEXT_WIDTH
	return l


## Shows `item_id`; `count` > 0 adds "x N" to the name.
func show_item(item_id: String, count: int = 0) -> void:
	_item_id = item_id
	var def: ItemDef = Content.get_item(item_id) if Content.has_item(item_id) else null
	_picture.set_item(item_id)
	_name.text = Content.item_name(item_id) + ("  x%d" % count if count > 1 else "")
	_section.text = PdaCatalog.category_name(def.category) if def != null else ""
	_desc.text = def.description if def != null else ""
	_facts.text = facts_text(def)
	_facts.visible = _facts.text != ""
	_tradeoffs.show_item(def, TEXT_WIDTH)


## Placeholder when nothing is selected: a title and an optional hint underneath.
func show_empty(message: String, hint: String = "") -> void:
	_item_id = ""
	_picture.set_item("")
	_name.text = message
	_section.text = ""
	_desc.text = hint
	_facts.visible = false
	_tradeoffs.visible = false


func get_item_id() -> String:
	return _item_id


func get_title() -> String:
	return _name.text


## One line of numbers for an item ("Damage 8 · Mines tier 1 · Food +30").
static func facts_text(def: ItemDef) -> String:
	if def == null:
		return ""
	var parts: PackedStringArray = []
	if def.damage > 0.0:
		parts.append("Damage %d" % int(def.damage))
	if def.tool_tier > 0:
		parts.append("Mines tier %d" % def.tool_tier)
	for k: Variant in def.consume_effects:
		var v := float(def.consume_effects[k])
		if v != 0.0:
			parts.append("%s %s%d" % [str(EFFECT_NAMES.get(str(k), str(k).capitalize())), "+" if v > 0.0 else "", int(v)])
	# A side-grade's stats are spelled out as gains and costs below (GearTradeoffs).
	for k: Variant in ({} if GearTradeoffs.is_side_grade(def) else def.stats):
		var stat_name := str(STAT_NAMES.get(str(k), str(k).capitalize()))
		if PERCENT_STATS.has(str(k)):
			parts.append("%s %d%%" % [stat_name, roundi(float(def.stats[k]) * PERCENT)])
		else:
			parts.append("%s %d" % [stat_name, int(float(def.stats[k]))])
	if def.max_stack > 1:
		parts.append("Stacks to %d" % def.max_stack)
	return "  ·  ".join(parts)
