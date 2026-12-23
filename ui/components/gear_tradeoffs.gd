class_name GearTradeoffs
extends VBoxContainer
## The "what you gain / what it costs" list of a side-grade (ItemDef.variant_of): every number that
## differs from the ordinary item, gains in green with a plus, costs in red with a minus (never colour
## alone). Worn gear without an ordinary counterpart lists its own bonuses and penalties. The lines come
## from the same data the host enforces, so the card can't promise something else.

const PERCENT := 100.0
## ItemDef.stats key -> [label, kind, higher is better]. Kinds: "count" (plain number), "metres",
## "percent" (fraction shown as a change), "flag" (label only).
const STATS: Dictionary = {
	"gather_power": ["hits per swing", "count", true],
	"gather_yield": ["of every drop", "count", true],
	"held_speed": ["movement while held", "percent", true],
	"no_seeds": ["Never finds seeds", "flag", false],
	"scan_reach": ["reach to wreckage", "metres", true],
	"wild_range": ["reach to wildlife", "metres", true],
	"scan_time": ["scan time", "percent", false],
	"scan_cone": ["Finds targets near the crosshair", "flag", true],
	"scan_steady": ["Losing the target restarts the scan", "flag", false],
	"o2_capacity": ["oxygen", "count", true],
	"o2_refill": ["oxygen refill speed", "percent", true],
	"sprint_speed": ["sprint speed", "percent", true],
	"stamina_drain": ["stamina use", "percent", false],
	"creature_guard": ["damage from creatures", "guard", true],
}


func _init() -> void:
	add_theme_constant_override(&"separation", 2)


## Fills the list for `def`; hidden when the item has nothing to trade.
func show_item(def: ItemDef, width: float) -> void:
	UiStyle.clear_children(self)
	var rows := lines(def)
	visible = not rows.is_empty()
	if not visible:
		return
	add_child(UiStyle.label(heading(def), UiStyle.VARIATION_DIM))
	for row: Dictionary in rows:
		var l := UiStyle.label(row_text(row))
		l.add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN if bool(row["gain"]) else UiStyle.COLOR_RED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = width
		add_child(l)


static func heading(def: ItemDef) -> String:
	return "Compared with the %s" % Content.item_name(def.variant_of) if def.variant_of != "" else "While worn"


static func row_text(row: Dictionary) -> String:
	return ("▲  " if bool(row["gain"]) else "▼  ") + str(row["text"])


## [{"text": String, "gain": bool}], gains first. Empty for ordinary items.
static func lines(def: ItemDef) -> Array[Dictionary]:
	var gains: Array[Dictionary] = []
	var costs: Array[Dictionary] = []
	if def == null or not is_side_grade(def):
		return gains
	var base := Content.get_item(def.variant_of) if def.variant_of != "" else null
	if base != null:
		if def.tool_kind != "" and not is_equal_approx(def.use_interval, base.use_interval):
			var faster := base.use_interval / maxf(def.use_interval, 0.01)
			_add(gains, costs, "%d%% %s swings" % [roundi(absf(faster - 1.0) * PERCENT), "faster" if faster > 1.0 else "slower"], faster > 1.0)
		if not is_equal_approx(def.damage, base.damage):
			_add(gains, costs, "%d damage instead of %d" % [roundi(def.damage), roundi(base.damage)], def.damage > base.damage)
	for key: String in STATS:
		var change := def.get_stat(key) - (base.get_stat(key) if base != null else 0.0)
		if is_zero_approx(change):
			continue
		var spec: Array = STATS[key]
		_add(gains, costs, _describe(spec, change), (change > 0.0) == bool(spec[2]))
	var locked := too_hard_names(def)
	if not locked.is_empty():
		_add(gains, costs, "Cannot break " + ", ".join(locked), false)
	gains.append_array(costs)
	return gains


## Side-grades name an ordinary item; other gear counts when some stat of it is a penalty.
static func is_side_grade(def: ItemDef) -> bool:
	if def.variant_of != "":
		return true
	for key: String in def.stats:
		if STATS.has(key) and (def.get_stat(key) > 0.0) != bool((STATS[key] as Array)[2]):
			return true
	return false


## Seams the ordinary tool of this tier breaks and this one can't, by name.
static func too_hard_names(def: ItemDef) -> PackedStringArray:
	var out := PackedStringArray()
	for id: String in Content.resource_nodes:
		var node := Content.get_resource_node(id)
		if node.required_tier <= def.tool_tier and GatherService.is_too_hard(def, node):
			out.append(node.display_name.to_lower() + "s")
	return out


static func _describe(spec: Array, change: float) -> String:
	var sign_text := "+" if change > 0.0 else "−"
	match str(spec[1]):
		"flag":
			return str(spec[0])
		"percent":
			return "%s%d%% %s" % [sign_text, roundi(absf(change) * PERCENT), spec[0]]
		"guard":
			return "%s%d%% %s" % ["−" if change > 0.0 else "+", roundi(absf(change) * PERCENT), spec[0]]
		"metres":
			return "%s%d m %s" % [sign_text, roundi(absf(change)), spec[0]]
	return "%s%d %s" % [sign_text, roundi(absf(change)), spec[0]]


static func _add(gains: Array[Dictionary], costs: Array[Dictionary], text: String, gain: bool) -> void:
	(gains if gain else costs).append({"text": text, "gain": gain})
