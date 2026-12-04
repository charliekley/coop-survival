class_name InventoryService
extends WorldService
## Server-authoritative inventories (players, equipment, containers, machine buffers).
## Clients hold read-only mirrors of the inventories they can see and send request_* RPCs.
## OWNER: agent B (inventory). The lead wrote a minimal working core; extend, don't break the API.
##
## Inventory ids (strings):
##   "player:<player_key>"    personal inventory; slots [0, HOTBAR_SLOTS) are the hotbar
##   "equip:<player_key>"     equipment slots (see EQUIP_SLOTS)
##   "container:<entity_id>"  storage boxes, backpacks
##   "machine:<entity_id>:in" / "machine:<entity_id>:out"  machine buffers (agent E)
##
## Replication: a player's own "player:"/"equip:" inventories go to that player; any other
## inventory goes to its viewers (server_set_viewer / request_open) - by default no one.

signal inventory_changed(inventory_id: String)
## Owning client + server: items were added to a player's inventory (pickup toasts).
signal items_received(player_key: String, item_id: String, count: int)

const PLAYER_SLOTS := 32
const HOTBAR_SLOTS := 8
const EQUIP_SLOTS: PackedStringArray = ["tank", "suit"]

## inventory_id -> Inventory (authoritative on server, mirrors on clients)
var inventories: Dictionary = {}
## inventory_id -> Array[int] peer ids that receive updates (besides the owner)
var viewers: Dictionary = {}


static func player_inv_id(player_key: String) -> String:
	return "player:" + player_key


static func equip_inv_id(player_key: String) -> String:
	return "equip:" + player_key


static func container_inv_id(entity_id: int) -> String:
	return "container:%d" % entity_id


func get_save_key() -> String:
	return "inventory"


func serialize() -> Dictionary:
	var out: Dictionary = {}
	for id: String in inventories:
		out[id] = (inventories[id] as Inventory).to_data()
	return {"inventories": out}


func deserialize(data: Dictionary) -> void:
	inventories.clear()
	var invs: Dictionary = data.get("inventories", {})
	for id: String in invs:
		var inv := Inventory.new(id, 0)
		inv.load_data(invs[id])
		inventories[id] = inv


func on_peer_ready(info: PlayerInfo) -> void:
	var inv_id := player_inv_id(info.player_key)
	if not inventories.has(inv_id):
		server_create_inventory(inv_id, PLAYER_SLOTS)
		_give_starting_items(info.player_key)
	if not inventories.has(equip_inv_id(info.player_key)):
		server_create_inventory(equip_inv_id(info.player_key), EQUIP_SLOTS.size())
	_send(inv_id)
	_send(equip_inv_id(info.player_key))


func on_peer_left(info: PlayerInfo) -> void:
	for id: String in viewers:
		(viewers[id] as Array).erase(info.peer_id)


func _give_starting_items(player_key: String) -> void:
	var inv: Inventory = inventories[player_inv_id(player_key)]
	for item_id: String in ["scanner", "ration_bar", "water_pouch"]:
		if Content.has_item(item_id):
			inv.add(item_id, 1 if item_id == "scanner" else 2)


# --- Queries (server: authoritative, client: mirror or null) -------------------------------------

func get_inventory(inventory_id: String) -> Inventory:
	return inventories.get(inventory_id)


func get_player_inventory(player_key: String) -> Inventory:
	return get_inventory(player_inv_id(player_key))


func get_local_inventory() -> Inventory:
	return get_inventory(player_inv_id(local_player_key()))


## Sum of an equipment stat for a player, e.g. "o2_capacity".
func get_equipment_stat(player_key: String, stat: String) -> float:
	var inv := get_inventory(equip_inv_id(player_key))
	var total := 0.0
	if inv:
		for s: Dictionary in inv.slots:
			if not s.is_empty():
				var def := Content.get_item(str(s["id"]))
				if def:
					total += def.get_stat(stat)
	return total


# --- Server API ---------------------------------------------------------------------------------

func server_create_inventory(inventory_id: String, size: int) -> Inventory:
	var inv: Inventory = inventories.get(inventory_id)
	if inv == null:
		inv = Inventory.new(inventory_id, size)
		inventories[inventory_id] = inv
	elif inv.size() < size:
		inv.resize(size)
	return inv


func server_remove_inventory(inventory_id: String) -> void:
	inventories.erase(inventory_id)
	viewers.erase(inventory_id)


## Give items to a player. Returns the count that did not fit.
func server_give(player_key: String, item_id: String, count: int) -> int:
	var inv := get_player_inventory(player_key)
	if inv == null:
		return count
	var left := inv.add(item_id, count)
	if left < count:
		server_changed(inv.inventory_id)
		var peer := peer_for_key(player_key)
		if peer > 0 and peer != multiplayer.get_unique_id():
			_notify_received.rpc_id(peer, player_key, item_id, count - left)
		items_received.emit(player_key, item_id, count - left)
	return left


## Remove all `items` from an inventory atomically. False (no change) if missing any.
func server_take(inventory_id: String, items: Dictionary) -> bool:
	var inv := get_inventory(inventory_id)
	if inv == null or not inv.remove_all(items):
		return false
	server_changed(inventory_id)
	return true


## Call after mutating an Inventory directly on the server, to replicate it.
func server_changed(inventory_id: String) -> void:
	inventory_changed.emit(inventory_id)
	_send(inventory_id)


func server_set_viewer(inventory_id: String, peer_id: int, viewing: bool) -> void:
	var list: Array = viewers.get(inventory_id, [])
	if viewing and not list.has(peer_id):
		list.append(peer_id)
		viewers[inventory_id] = list
		_send(inventory_id)
	elif not viewing:
		list.erase(peer_id)


func _recipients(inventory_id: String) -> Array[int]:
	var out: Array[int] = []
	var colon := inventory_id.find(":")
	var prefix := inventory_id.substr(0, colon)
	if prefix == "player" or prefix == "equip":
		var peer := peer_for_key(inventory_id.substr(colon + 1))
		if peer > 0:
			out.append(peer)
	for p: Variant in viewers.get(inventory_id, []):
		if not out.has(int(p)):
			out.append(int(p))
	return out


func _send(inventory_id: String) -> void:
	if not is_server():
		return
	var inv := get_inventory(inventory_id)
	if inv == null:
		return
	var me := multiplayer.get_unique_id()
	for peer: int in _recipients(inventory_id):
		if peer != me:
			_rpc_snapshot.rpc_id(peer, inv.to_data())


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(data: Dictionary) -> void:
	var id := str(data.get("id", ""))
	var inv: Inventory = inventories.get(id)
	if inv == null:
		inv = Inventory.new(id, 0)
		inventories[id] = inv
	inv.load_data(data)
	inventory_changed.emit(id)


@rpc("authority", "call_remote", "reliable")
func _notify_received(player_key: String, item_id: String, count: int) -> void:
	items_received.emit(player_key, item_id, count)


# --- Client requests ----------------------------------------------------------------------------

## Move `count` items (-1 = whole stack) between slots. Inventories must be accessible to the caller.
func request_move(from_inv: String, from_slot: int, to_inv: String, to_slot: int, count: int = -1) -> void:
	_srv_move.rpc_id(1, from_inv, from_slot, to_inv, to_slot, count)


@rpc("any_peer", "call_local", "reliable")
func _srv_move(from_inv: String, from_slot: int, to_inv: String, to_slot: int, count: int) -> void:
	if not is_server():
		return
	var peer := sender_peer()
	if not (_can_access(peer, from_inv) and _can_access(peer, to_inv)):
		return
	var a := get_inventory(from_inv)
	var b := get_inventory(to_inv)
	if a == null or b == null or from_slot < 0 or from_slot >= a.size() or to_slot < 0 or to_slot >= b.size():
		return
	var src := a.get_slot(from_slot)
	if src.is_empty():
		return
	var dst := b.get_slot(to_slot)
	var n := int(src["count"]) if count < 0 else mini(count, int(src["count"]))
	if dst.is_empty() or dst["id"] == src["id"]:
		var def := Content.get_item(str(src["id"]))
		var stack := def.max_stack if def else 99
		var have := 0 if dst.is_empty() else int(dst["count"])
		n = mini(n, stack - have)
		if n <= 0:
			return
		a.take_slot(from_slot, n)
		b.set_slot(to_slot, str(src["id"]), have + n)
	elif count < 0:
		# Swap whole stacks.
		var tmp := dst.duplicate()
		b.set_slot(to_slot, str(src["id"]), int(src["count"]))
		a.set_slot(from_slot, str(tmp["id"]), int(tmp["count"]))
	else:
		return
	server_changed(from_inv)
	if to_inv != from_inv:
		server_changed(to_inv)


## Can `peer` touch this inventory? Own player/equip inventories, or any it is viewing.
func _can_access(peer: int, inventory_id: String) -> bool:
	var key := world.session.get_player_key(peer)
	if inventory_id == player_inv_id(key) or inventory_id == equip_inv_id(key):
		return true
	return (viewers.get(inventory_id, []) as Array).has(peer)


## Open a container/machine buffer to receive updates and be allowed to move items.
## OWNER B: add a distance check against the entity (see BuildService.get_piece_node).
func request_open(inventory_id: String) -> void:
	_srv_open.rpc_id(1, inventory_id, true)


func request_close(inventory_id: String) -> void:
	_srv_open.rpc_id(1, inventory_id, false)


@rpc("any_peer", "call_local", "reliable")
func _srv_open(inventory_id: String, open: bool) -> void:
	if not is_server() or not inventories.has(inventory_id):
		return
	if inventory_id.begins_with("player:") or inventory_id.begins_with("equip:"):
		return
	server_set_viewer(inventory_id, sender_peer(), open)


## Consume the item in a slot of the caller's inventory (food, water, O2 canister...).
## TODO(agent B/A): apply ItemDef.consume_effects through world.survival.server_apply_effects.
func request_consume(slot: int) -> void:
	_srv_consume.rpc_id(1, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_consume(slot: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var inv := get_player_inventory(key)
	if inv == null:
		return
	var s := inv.get_slot(slot)
	if s.is_empty():
		return
	var def := Content.get_item(str(s["id"]))
	if def == null or not def.is_consumable():
		return
	inv.take_slot(slot, 1)
	server_changed(inv.inventory_id)
	world.survival.server_apply_effects(key, def.consume_effects)
