class_name InventoryActions
extends RefCounted
## Click/drag behaviour shared by all inventory grids of one screen: click-to-pick/click-to-drop,
## split, quick move, equip, consume, drop. Only calls `request_*` on the inventory service
## (never `server_*`), and tolerates methods that are not implemented yet.

signal selection_changed
signal picked_changed

const HOTBAR_COUNT := 8

var world: World
## inventory_id -> inventory_id that shift-click moves into (set by the owning screen).
var quick_targets: Dictionary = {}
## {"inv": String, "slot": int} of the stack held by click-to-pick, or {}.
var picked: Dictionary = {}
## {"inv": String, "slot": int} of the last clicked non-empty stack (for the detail panel), or {}.
var selected: Dictionary = {}


func _init(p_world: World = null) -> void:
	world = p_world


func get_service() -> InventoryService:
	return world.inventory if world != null else null


func stack_at(inv_id: String, slot: int) -> Dictionary:
	var svc := get_service()
	if svc == null:
		return {}
	var inv := svc.get_inventory(inv_id)
	return inv.get_slot(slot) if inv != null else {}


func local_inv_id() -> String:
	return InventoryService.player_inv_id(world.local_player_key()) if world != null else ""


func local_equip_id() -> String:
	return InventoryService.equip_inv_id(world.local_player_key()) if world != null else ""


func is_picked(inv_id: String, slot: int) -> bool:
	return not picked.is_empty() and picked["inv"] == inv_id and picked["slot"] == slot


func is_selected(inv_id: String, slot: int) -> bool:
	return not selected.is_empty() and selected["inv"] == inv_id and selected["slot"] == slot


func clear_picked() -> void:
	if not picked.is_empty():
		picked = {}
		picked_changed.emit()


func clear_all() -> void:
	picked = {}
	selected = {}
	picked_changed.emit()
	selection_changed.emit()


func click_slot(inv_id: String, slot: int, mouse_button: int, shift: bool) -> void:
	var stack := stack_at(inv_id, slot)
	if mouse_button == MOUSE_BUTTON_RIGHT:
		if not stack.is_empty() and int(stack.get("count", 0)) > 1:
			split(inv_id, slot)
		_select(inv_id, slot, stack)
		return
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	if shift and not stack.is_empty():
		quick_move(inv_id, slot)
		return
	if not picked.is_empty():
		if not is_picked(inv_id, slot):
			move(str(picked["inv"]), int(picked["slot"]), inv_id, slot)
		clear_picked()
		_select(inv_id, slot, stack)
		return
	if not stack.is_empty():
		picked = {"inv": inv_id, "slot": slot}
		picked_changed.emit()
	_select(inv_id, slot, stack)


func _select(inv_id: String, slot: int, stack: Dictionary) -> void:
	selected = {} if stack.is_empty() else {"inv": inv_id, "slot": slot}
	selection_changed.emit()


func move(from_inv: String, from_slot: int, to_inv: String, to_slot: int, count: int = -1) -> void:
	var svc := get_service()
	if svc != null and svc.has_method("request_move"):
		svc.request_move(from_inv, from_slot, to_inv, to_slot, count)


## Right-click: move half the stack into the first free slot of the same inventory.
func split(inv_id: String, slot: int) -> void:
	var stack := stack_at(inv_id, slot)
	var half := int(stack.get("count", 0)) >> 1
	if half <= 0:
		return
	var svc := get_service()
	var inv := svc.get_inventory(inv_id) if svc != null else null
	if inv == null:
		return
	for i in inv.size():
		if i != slot and inv.is_slot_empty(i):
			move(inv_id, slot, inv_id, i, half)
			return


## Shift-click: move a stack to the paired inventory (or hotbar <-> backpack, or into equipment).
func quick_move(inv_id: String, slot: int) -> void:
	var svc := get_service()
	if svc == null:
		return
	var stack := stack_at(inv_id, slot)
	if stack.is_empty():
		return
	var item_id := str(stack["id"])
	var from_range := Vector2i(0, 1 << 20)
	var to_inv := str(quick_targets.get(inv_id, ""))
	var to_range := Vector2i(0, 1 << 20)
	if to_inv == "":
		if inv_id == local_inv_id():
			var def := Content.get_item(item_id) if Content.has_item(item_id) else null
			if def != null and def.equip_slot != "" and InventoryService.EQUIP_SLOTS.has(def.equip_slot):
				to_inv = local_equip_id()
				to_range = Vector2i(InventoryService.EQUIP_SLOTS.find(def.equip_slot), InventoryService.EQUIP_SLOTS.find(def.equip_slot) + 1)
			else:
				to_inv = inv_id
				if slot < HOTBAR_COUNT:
					to_range = Vector2i(HOTBAR_COUNT, 1 << 20)
				else:
					to_range = Vector2i(0, HOTBAR_COUNT)
		elif inv_id == local_equip_id():
			to_inv = local_inv_id()
		else:
			return
	var target := svc.get_inventory(to_inv)
	if target == null:
		return
	var to_slot := find_target_slot(target, item_id, to_range, inv_id == to_inv, slot)
	if to_slot >= 0:
		move(inv_id, slot, to_inv, to_slot)


## First slot in [range.x, range.y) that already holds `item_id` with room, else first empty.
static func find_target_slot(target: Inventory, item_id: String, slot_range: Vector2i, same_inv: bool, skip_slot: int) -> int:
	var def := Content.get_item(item_id) if Content.has_item(item_id) else null
	var stack_max := def.max_stack if def != null else 99
	var first_empty := -1
	for i in range(slot_range.x, mini(slot_range.y, target.size())):
		if same_inv and i == skip_slot:
			continue
		var s := target.get_slot(i)
		if s.is_empty():
			if first_empty < 0:
				first_empty = i
		elif s["id"] == item_id and int(s["count"]) < stack_max:
			return i
	return first_empty


func consume(slot: int) -> void:
	var svc := get_service()
	if svc != null and svc.has_method("request_consume"):
		svc.request_consume(slot)


func equip(slot: int) -> void:
	var svc := get_service()
	if svc != null and svc.has_method("request_equip"):
		svc.call("request_equip", slot)


func drop(slot: int, count: int = -1) -> void:
	var svc := get_service()
	if svc != null and svc.has_method("request_drop"):
		var stack := stack_at(local_inv_id(), slot)
		svc.call("request_drop", slot, int(stack.get("count", 1)) if count < 0 else count)


func can_equip() -> bool:
	var svc := get_service()
	return svc != null and svc.has_method("request_equip")


func can_drop() -> bool:
	var svc := get_service()
	return svc != null and svc.has_method("request_drop")
