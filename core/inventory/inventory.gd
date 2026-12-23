class_name Inventory
extends RefCounted
## Pure-data slot inventory. No networking, no nodes: the InventoryService owns instances on the
## server and mirrors snapshots on clients. Each slot is {"id": String, "count": int} or empty {}.

signal changed

var inventory_id: String = ""
var slots: Array[Dictionary] = []


func _init(p_id: String = "", size: int = 0) -> void:
	inventory_id = p_id
	resize(size)


func resize(size: int) -> void:
	while slots.size() < size:
		slots.append({})
	if slots.size() > size:
		slots.resize(size)


func size() -> int:
	return slots.size()


func is_slot_empty(index: int) -> bool:
	return slots[index].is_empty()


func get_slot(index: int) -> Dictionary:
	if index < 0 or index >= slots.size():
		return {}
	return slots[index]


func count_of(item_id: String) -> int:
	var total := 0
	for s: Dictionary in slots:
		if s.get("id", "") == item_id:
			total += int(s["count"])
	return total


func has_items(items: Dictionary) -> bool:
	for k: Variant in items:
		if count_of(str(k)) < int(items[k]):
			return false
	return true


static func _max_stack(item_id: String) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	var content: Node = tree.root.get_node_or_null(^"Content") if tree else null
	if content and content.has_method("get_item"):
		var def: ItemDef = content.call("get_item", item_id)
		if def:
			return def.max_stack
	return 99


## How many of `item_id` would fit.
func space_for(item_id: String) -> int:
	var stack := _max_stack(item_id)
	var space := 0
	for s: Dictionary in slots:
		if s.is_empty():
			space += stack
		elif s["id"] == item_id:
			space += maxi(0, stack - int(s["count"]))
	return space


func can_add_all(items: Dictionary) -> bool:
	# Conservative: simulate on a copy.
	var copy := duplicate_inventory()
	for k: Variant in items:
		if copy.add(str(k), int(items[k])) > 0:
			return false
	return true


## Adds items, filling existing stacks first. Returns the amount that did NOT fit.
## `empty_order` lists the slot indices to try, in order, once existing stacks are full
## (empty = every slot from 0); slots it leaves out are not used.
func add(item_id: String, count: int, empty_order: PackedInt32Array = PackedInt32Array()) -> int:
	if count <= 0 or item_id.is_empty():
		return 0
	SeedGenes.ensure(item_id)
	var stack := _max_stack(item_id)
	var left := count
	for s: Dictionary in slots:
		if left == 0:
			break
		if not s.is_empty() and s["id"] == item_id and int(s["count"]) < stack:
			var n := mini(left, stack - int(s["count"]))
			s["count"] = int(s["count"]) + n
			left -= n
	var order := empty_order
	if order.is_empty():
		order = PackedInt32Array(range(slots.size()))
	for i: int in order:
		if left == 0:
			break
		if i >= 0 and i < slots.size() and slots[i].is_empty():
			var n := mini(left, stack)
			slots[i] = {"id": item_id, "count": n}
			left -= n
	if left != count:
		changed.emit()
	return left


## Removes up to `count`; returns how many were removed. Takes from the last stacks first.
func remove(item_id: String, count: int) -> int:
	var left := count
	for i in range(slots.size() - 1, -1, -1):
		if left == 0:
			break
		var s := slots[i]
		if not s.is_empty() and s["id"] == item_id:
			var n := mini(left, int(s["count"]))
			s["count"] = int(s["count"]) - n
			left -= n
			if int(s["count"]) <= 0:
				slots[i] = {}
	if left != count:
		changed.emit()
	return count - left


## Removes all `items` atomically; returns false (and changes nothing) if any is missing.
func remove_all(items: Dictionary) -> bool:
	if not has_items(items):
		return false
	for k: Variant in items:
		remove(str(k), int(items[k]))
	return true


func take_slot(index: int, count: int = -1) -> Dictionary:
	var s := get_slot(index)
	if s.is_empty():
		return {}
	var n := int(s["count"]) if count < 0 else mini(count, int(s["count"]))
	var out := {"id": s["id"], "count": n}
	s["count"] = int(s["count"]) - n
	if int(s["count"]) <= 0:
		slots[index] = {}
	changed.emit()
	return out


func set_slot(index: int, item_id: String, count: int) -> void:
	SeedGenes.ensure(item_id)
	slots[index] = {} if count <= 0 or item_id.is_empty() else {"id": item_id, "count": count}
	changed.emit()


func swap_slots(a: int, b: int) -> void:
	var tmp := slots[a]
	slots[a] = slots[b]
	slots[b] = tmp
	changed.emit()


## Merge and reorder the slots in [from, to): full stacks first, ordered by `sort_key(item_id)` (a
## String; ties by id), empty slots last. Slots outside the range are untouched.
func sort_range(from: int, to: int, sort_key: Callable) -> void:
	from = clampi(from, 0, slots.size())
	to = clampi(to, from, slots.size())
	var counts: Dictionary = {}
	for i in range(from, to):
		var s := slots[i]
		if not s.is_empty():
			counts[s["id"]] = int(counts.get(s["id"], 0)) + int(s["count"])
	var ids: Array = counts.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ka := "%s|%s" % [str(sort_key.call(str(a))), a]
		var kb := "%s|%s" % [str(sort_key.call(str(b))), b]
		return ka < kb)
	var i := from
	for id: Variant in ids:
		var left := int(counts[id])
		var cap := maxi(1, _max_stack(str(id)))
		while left > 0 and i < to:
			var n := mini(cap, left)
			slots[i] = {"id": str(id), "count": n}
			left -= n
			i += 1
	while i < to:
		slots[i] = {}
		i += 1
	changed.emit()


func clear() -> void:
	for i in slots.size():
		slots[i] = {}
	changed.emit()


func is_empty() -> bool:
	for s: Dictionary in slots:
		if not s.is_empty():
			return false
	return true


## All contents merged as {item_id: count}.
func to_counts() -> Dictionary:
	var out: Dictionary = {}
	for s: Dictionary in slots:
		if not s.is_empty():
			out[s["id"]] = int(out.get(s["id"], 0)) + int(s["count"])
	return out


func duplicate_inventory() -> Inventory:
	var inv := Inventory.new(inventory_id, 0)
	inv.load_data(to_data())
	return inv


## JSON-safe snapshot (used for saves AND network snapshots).
func to_data() -> Dictionary:
	var arr: Array = []
	for s: Dictionary in slots:
		arr.append({} if s.is_empty() else {"id": s["id"], "count": int(s["count"])})
	return {"id": inventory_id, "slots": arr}


func load_data(data: Dictionary) -> void:
	inventory_id = str(data.get("id", inventory_id))
	var arr: Array = data.get("slots", [])
	slots.clear()
	for s: Variant in arr:
		var d: Dictionary = s if s is Dictionary else {}
		if d.is_empty() or int(d.get("count", 0)) <= 0:
			slots.append({})
		else:
			SeedGenes.ensure(str(d["id"]))
			slots.append({"id": str(d["id"]), "count": int(d["count"])})
	changed.emit()
