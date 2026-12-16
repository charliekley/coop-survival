class_name SorterMachine
extends Machine
## Auto sorter: items put in its input slots (by hand, a transfer link or a machine pushing output)
## are sent one at a time (every work_time seconds, while powered) to storage crates within
## params.reach by rules (settings {"rules": [{"crate": entity id, "filter": f}]}, at most
## params.max_rules). A filter is an item id, "cat:<ItemDef.Category>" or "*" (everything else).
## Exact item rules win over category rules, which win over "*". Unmatched items wait in the sorter.

const RULES_KEY := "rules"
const ANY := "*"
const CATEGORY_PREFIX := "cat:"

var _timer: float = 0.0


func is_configurable() -> bool:
	return true


func get_reach() -> float:
	return float(machine_def.params.get("reach", 0.0)) if machine_def else 0.0


func get_rules() -> Array:
	var r: Variant = get_settings().get(RULES_KEY, [])
	return r if r is Array else []


## Storage crates within reach, nearest first. Every peer.
func get_crates() -> Array[Machine]:
	var out: Array[Machine] = []
	if world == null or world.power == null:
		return out
	for m: Machine in world.power.get_machines():
		if m is StorageMachine and m.global_position.distance_to(global_position) <= get_reach():
			out.append(m)
	out.sort_custom(func(a: Machine, b: Machine) -> bool:
		return a.global_position.distance_squared_to(global_position) < b.global_position.distance_squared_to(global_position))
	return out


static func is_valid_filter(f: String) -> bool:
	if f == ANY or Content.has_item(f):
		return true
	return f.begins_with(CATEGORY_PREFIX) and f.substr(CATEGORY_PREFIX.length()).is_valid_int()


## 3 = exact item, 2 = category, 1 = anything, 0 = no match.
static func match_rank(filter: String, item_id: String) -> int:
	if filter == item_id:
		return 3
	if filter.begins_with(CATEGORY_PREFIX):
		var def := Content.get_item(item_id) if Content.has_item(item_id) else null
		return 2 if def != null and str(def.category) == filter.substr(CATEGORY_PREFIX.length()) else 0
	return 1 if filter == ANY else 0


func validate_settings(_player_key: String, data: Dictionary) -> Dictionary:
	var raw: Variant = data.get(RULES_KEY, [])
	if not (raw is Array):
		return {"error": "Bad rules"}
	var crate_ids: Array[int] = []
	for m: Machine in get_crates():
		crate_ids.append(m.entity_id)
	var rules: Array = []
	for r: Variant in raw:
		if not (r is Dictionary):
			continue
		var crate := int((r as Dictionary).get("crate", 0))
		var f := str((r as Dictionary).get("filter", ""))
		if f == "":
			continue
		if not crate_ids.has(crate):
			return {"error": "Crate out of reach"}
		if not is_valid_filter(f):
			return {"error": "Unknown filter"}
		rules.append({"crate": crate, "filter": f})
	if rules.size() > int(machine_def.params.get("max_rules", 0)):
		return {"error": "Too many rules"}
	return {RULES_KEY: rules} if not rules.is_empty() else {}


## Server: the crate inventory `item_id` should go to ("" = none with room).
func target_for(item_id: String) -> String:
	var best := ""
	var best_rank := 0
	for r: Variant in get_rules():
		var rank := match_rank(str((r as Dictionary)["filter"]), item_id)
		if rank <= best_rank:
			continue
		var m := world.power.get_machine(int((r as Dictionary)["crate"]))
		if m == null or not (m is StorageMachine) or m.global_position.distance_to(global_position) > get_reach():
			continue
		var inv_id := m.link_input_for(item_id)
		if inv_id != "":
			best = inv_id
			best_rank = rank
	return best


func _next() -> Dictionary:
	var inv := _inv(get_input_inventory_id())
	if inv == null:
		return {}
	for s: Dictionary in inv.slots:
		if s.is_empty():
			continue
		var to := target_for(str(s["id"]))
		if to != "":
			return {"item": str(s["id"]), "to": to}
	return {}


func pre_tick(_delta: float) -> void:
	_wants_power = not _next().is_empty()


func machine_tick(delta: float) -> void:
	var inv := _inv(get_input_inventory_id())
	if inv == null:
		return
	if get_rules().is_empty():
		set_status("Set crate filters")
		return
	var move := _next()
	if move.is_empty():
		set_status("Idle" if inv.is_empty() else "No crate for what's left")
		return
	if not powered:
		set_status("No power")
		return
	_timer += delta
	var interval := maxf(0.01, machine_def.work_time)
	while _timer >= interval and not move.is_empty():
		_timer -= interval
		_move_items(get_input_inventory_id(), str(move["to"]), str(move["item"]), 1)
		move = _next()
	set_status("Sorting")


func accepts_from(src: Machine, item_id: String) -> String:
	if src == self:
		return ""
	return link_input_for(item_id)


func link_output_id() -> String:
	return ""
