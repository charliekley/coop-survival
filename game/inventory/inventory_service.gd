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
## Owning client + server: items given to a player didn't fit and fell to the ground beside them.
signal items_overflowed(player_key: String, item_id: String, count: int)
## Server: a player ate, drank or used a consumable (after its effects were applied).
signal item_consumed(player_key: String, item_id: String)

## Every new player starts with these (two of each); the audit in tests/unit/progression reads it.
const STARTING_ITEMS: Array[String] = ["ration_bar", "water_pouch"]
const PLAYER_SLOTS := 32
const HOTBAR_SLOTS := 8
## Equipment slot ids in slot order: tank (O2), suit (thruster pack), layer (heat-shield weave / mantle).
## New slots go at the end; older saves' equipment inventories grow to fit in on_peer_ready.
const EQUIP_SLOTS: PackedStringArray = ["tank", "suit", "layer", "module"]

## Max distance (m) between a player and a container/machine position (see register_container_locator).
@export var container_reach: float = 6.0
## Max distance (m) between a player and a pickup.
@export var pickup_reach: float = 4.5
## Dropped stacks appear this far in front of the player, lifted `drop_lift` above the ground.
@export var drop_distance: float = 1.0
@export var drop_lift: float = 0.25
## Above this height over the terrain the player's own height is used (standing on a structure).
@export var drop_structure_threshold: float = 1.5
## Items that do not fit in a player's inventory (server_give) fall to the ground as pickups.
@export var drop_overflow: bool = true
## Oldest pickups are removed beyond this many.
@export var max_pickups: int = 150
## The first N player inventory slots are the hotbar; "deposit matching" leaves them alone.
@export var hotbar_slots: int = 8

## inventory_id -> Inventory (authoritative on server, mirrors on clients)
var inventories: Dictionary = {}
## inventory_id -> Array[int] peer ids that receive updates (besides the owner)
var viewers: Dictionary = {}
## Container node holding the world pickups (replicated by a MultiplayerSpawner).
var pickup_container: Node3D

## peer id -> Array[String] of inventory ids it opened, most recent last (server).
var _open_by_peer: Dictionary = {}
## prefix -> Callable(inventory_id) -> Vector3 (Vector3.INF = unknown)
var _locators: Dictionary = {}
## entity id -> ItemPickup (all peers)
var _pickup_nodes: Dictionary = {}
## Server: pickup entity ids oldest first.
var _pickup_order: Array[int] = []


static func player_inv_id(player_key: String) -> String:
	return "player:" + player_key


static func equip_inv_id(player_key: String) -> String:
	return "equip:" + player_key


static func container_inv_id(entity_id: int) -> String:
	return "container:%d" % entity_id


func _ready() -> void:
	pickup_container = world.make_entity_container("Pickups", _spawn_pickup)


func get_save_key() -> String:
	return "inventory"


func serialize() -> Dictionary:
	var out: Dictionary = {}
	for id: String in inventories:
		out[id] = (inventories[id] as Inventory).to_data()
	var pickups: Array = []
	for id: int in _pickup_order:
		var p: ItemPickup = _pickup_nodes.get(id)
		if p:
			pickups.append({"item": p.item_id, "count": p.count, "pos": Codec.v3(p.position)})
	return {"inventories": out, "pickups": pickups}


func deserialize(data: Dictionary) -> void:
	inventories.clear()
	var invs: Dictionary = data.get("inventories", {})
	for id: String in invs:
		var inv := Inventory.new(id, 0)
		inv.load_data(invs[id])
		inventories[id] = inv
	if not is_server():
		return
	for id: int in _pickup_order.duplicate():
		_remove_pickup(id)
	for p: Variant in data.get("pickups", []):
		var d: Dictionary = p
		SeedGenes.ensure(str(d.get("item", "")))
		if Content.has_item(str(d.get("item", ""))) and int(d.get("count", 0)) > 0:
			_spawn_pickup_node(str(d["item"]), int(d["count"]), Codec.to_v3(d.get("pos")))


func on_peer_ready(info: PlayerInfo) -> void:
	var inv_id := player_inv_id(info.player_key)
	if not inventories.has(inv_id):
		server_create_inventory(inv_id, PLAYER_SLOTS)
		_give_starting_items(info.player_key)
	var eq := get_inventory(equip_inv_id(info.player_key))
	if eq == null:
		server_create_inventory(equip_inv_id(info.player_key), EQUIP_SLOTS.size())
	elif eq.size() < EQUIP_SLOTS.size():
		eq.resize(EQUIP_SLOTS.size())
	_send(inv_id)
	_send(equip_inv_id(info.player_key))


func on_peer_left(info: PlayerInfo) -> void:
	for id: String in viewers:
		(viewers[id] as Array).erase(info.peer_id)
	_open_by_peer.erase(info.peer_id)


func _give_starting_items(player_key: String) -> void:
	var inv: Inventory = inventories[player_inv_id(player_key)]
	for item_id: String in STARTING_ITEMS:
		if Content.has_item(item_id):
			inv.add(item_id, 2)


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


## Give items to a player. Returns the count that did not fit (and was not dropped).
## With `drop_overflow` (and allow_overflow_drop) the remainder falls to the ground at the player's feet.
func server_give(player_key: String, item_id: String, count: int, allow_overflow_drop: bool = true) -> int:
	var inv := get_player_inventory(player_key)
	if inv == null:
		return count
	var left := inv.add(item_id, count, _give_order(inv, item_id))
	if left < count:
		server_changed(inv.inventory_id)
		var peer := peer_for_key(player_key)
		if peer > 0 and peer != multiplayer.get_unique_id():
			_notify_received.rpc_id(peer, player_key, item_id, count - left)
		items_received.emit(player_key, item_id, count - left)
	if left > 0 and allow_overflow_drop and drop_overflow:
		left = _drop_overflow(player_key, item_id, left)
	return left


## Tools go to the hotbar first (moving a raw or refined material stack out of the hotbar into the
## backpack if the hotbar is full); raw and refined materials go to the backpack first so the hotbar
## stays free for tools. Everything else keeps the plain slot order.
func _give_order(inv: Inventory, item_id: String) -> PackedInt32Array:
	var hot := mini(hotbar_slots, inv.size())
	var hotbar := PackedInt32Array(range(hot))
	var backpack := PackedInt32Array(range(hot, inv.size()))
	if is_hotbar_tool(item_id):
		if not _has_open_stack(inv, item_id):
			_free_hotbar_slot(inv, hot)
		return hotbar + backpack
	if _is_material(item_id):
		return backpack + hotbar
	return PackedInt32Array()


## Items that belong on the hotbar when picked up or crafted.
static func is_hotbar_tool(item_id: String) -> bool:
	var def := Content.get_item(item_id)
	return def != null and (def.category == ItemDef.Category.TOOL or not def.tool_kind.is_empty())


static func _is_material(item_id: String) -> bool:
	var def := Content.get_item(item_id)
	return def != null and def.category in [ItemDef.Category.RESOURCE, ItemDef.Category.REFINED]


static func _has_open_stack(inv: Inventory, item_id: String) -> bool:
	var def := Content.get_item(item_id)
	var stack := def.max_stack if def != null else 1
	for i in inv.size():
		var s := inv.get_slot(i)
		if not s.is_empty() and str(s["id"]) == item_id and int(s["count"]) < stack:
			return true
	return false


## With no empty hotbar slot, moves the last material stack in the hotbar to an empty backpack slot.
func _free_hotbar_slot(inv: Inventory, hot: int) -> void:
	for i in hot:
		if inv.is_slot_empty(i):
			return
	var free := -1
	for i in range(hot, inv.size()):
		if inv.is_slot_empty(i):
			free = i
			break
	if free < 0:
		return
	for i in range(hot - 1, -1, -1):
		if _is_material(str(inv.get_slot(i).get("id", ""))):
			inv.swap_slots(i, free)
			return


func _drop_overflow(player_key: String, item_id: String, count: int) -> int:
	var player := world.players.get_player_by_key(player_key)
	if player == null:
		return count
	server_spawn_pickup(item_id, count, _drop_position(player))
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_notify_overflow.rpc_id(peer, player_key, item_id, count)
	items_overflowed.emit(player_key, item_id, count)
	return 0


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
	var stack: Array = _open_by_peer.get(peer_id, [])
	if viewing:
		if not list.has(peer_id):
			list.append(peer_id)
			viewers[inventory_id] = list
		stack.erase(inventory_id)
		stack.append(inventory_id)
		_open_by_peer[peer_id] = stack
		_send(inventory_id)
	else:
		list.erase(peer_id)
		stack.erase(inventory_id)


## Let other systems tell us where an inventory physically is, so access can be distance checked.
## `locator(inventory_id: String) -> Vector3` returns Vector3.INF when it does not know the id.
## `prefix` is matched with begins_with, e.g. "container:".
func register_container_locator(prefix: String, locator: Callable) -> void:
	_locators[prefix] = locator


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


@rpc("authority", "call_remote", "reliable")
func _notify_overflow(player_key: String, item_id: String, count: int) -> void:
	items_overflowed.emit(player_key, item_id, count)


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
	if server_move(from_inv, from_slot, to_inv, to_slot, count):
		server_changed(from_inv)
		if to_inv != from_inv:
			server_changed(to_inv)


## Server: move items between slots with all slot rules applied (no access check). True if anything moved.
func server_move(from_inv: String, from_slot: int, to_inv: String, to_slot: int, count: int = -1) -> bool:
	var a := get_inventory(from_inv)
	var b := get_inventory(to_inv)
	if a == null or b == null or from_slot < 0 or from_slot >= a.size() or to_slot < 0 or to_slot >= b.size():
		return false
	if a == b and from_slot == to_slot:
		return false
	var src := a.get_slot(from_slot)
	if src.is_empty() or count == 0:
		return false
	var src_id := str(src["id"])
	if not _accepts(to_inv, to_slot, src_id):
		return false
	var dst := b.get_slot(to_slot)
	var n := int(src["count"]) if count < 0 else mini(count, int(src["count"]))
	if dst.is_empty() or dst["id"] == src["id"]:
		var def := Content.get_item(src_id)
		var stack := def.max_stack if def else 99
		if to_inv.begins_with("equip:"):
			stack = 1
		var have := 0 if dst.is_empty() else int(dst["count"])
		n = mini(n, stack - have)
		if n <= 0:
			return false
		a.take_slot(from_slot, n)
		b.set_slot(to_slot, src_id, have + n)
		return true
	if count < 0 or count >= int(src["count"]):
		# Swap whole stacks (both directions must be legal).
		var dst_id := str(dst["id"])
		if not _accepts(from_inv, from_slot, dst_id):
			return false
		if to_inv.begins_with("equip:") and int(src["count"]) > 1:
			return false
		if from_inv.begins_with("equip:") and int(dst["count"]) > 1:
			return false
		var tmp := dst.duplicate()
		b.set_slot(to_slot, src_id, int(src["count"]))
		a.set_slot(from_slot, str(tmp["id"]), int(tmp["count"]))
		return true
	return false


## Can this item be placed into that slot? (equipment slot types, read-only machine outputs)
func _accepts(inventory_id: String, slot: int, item_id: String) -> bool:
	if inventory_id.begins_with("equip:"):
		var def := Content.get_item(item_id)
		return def != null and slot >= 0 and slot < EQUIP_SLOTS.size() and def.equip_slot == EQUIP_SLOTS[slot]
	if inventory_id.begins_with("machine:") and inventory_id.ends_with(":out"):
		return false
	return true


func _player_node(peer: int) -> Player:
	return world.players.get_player_by_key(world.session.get_player_key(peer))


## Can `peer` touch this inventory? Own player/equip inventories, or any it is viewing within reach.
func _can_access(peer: int, inventory_id: String) -> bool:
	var key := world.session.get_player_key(peer)
	if inventory_id == player_inv_id(key) or inventory_id == equip_inv_id(key):
		return true
	return (viewers.get(inventory_id, []) as Array).has(peer) and _in_reach(peer, inventory_id)


## True when no locator knows the inventory, or the player is within `container_reach` of it.
func _in_reach(peer: int, inventory_id: String) -> bool:
	for prefix: String in _locators:
		if inventory_id.begins_with(prefix):
			var loc: Callable = _locators[prefix]
			if not loc.is_valid():
				continue
			var pos: Vector3 = loc.call(inventory_id)
			if pos == Vector3.INF:
				continue
			var player := _player_node(peer)
			return player != null and player.global_position.distance_to(pos) <= container_reach
	return true


## Open a container/machine buffer to receive updates and be allowed to move items.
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
	if open and not _in_reach(sender_peer(), inventory_id):
		return
	server_set_viewer(inventory_id, sender_peer(), open)


## Equip the item in `slot` of the caller's inventory (swaps with what is worn).
func request_equip(slot: int) -> void:
	_srv_equip.rpc_id(1, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_equip(slot: int) -> void:
	if is_server():
		server_equip(sender_key(), slot)


## Server: equip. Returns false (no change) if the item is not equippable or there is no room to swap.
func server_equip(key: String, slot: int) -> bool:
	var inv := get_player_inventory(key)
	var eq := get_inventory(equip_inv_id(key))
	if inv == null or eq == null:
		return false
	var s := inv.get_slot(slot)
	if s.is_empty():
		return false
	var def := Content.get_item(str(s["id"]))
	if def == null:
		return false
	var idx := EQUIP_SLOTS.find(def.equip_slot)
	if idx < 0 or idx >= eq.size():
		return false
	var old := eq.get_slot(idx).duplicate()
	if old.is_empty():
		inv.take_slot(slot, 1)
		eq.set_slot(idx, def.id, 1)
	elif int(s["count"]) == 1:
		inv.set_slot(slot, str(old["id"]), int(old["count"]))
		eq.set_slot(idx, def.id, 1)
	else:
		if inv.space_for(str(old["id"])) < int(old["count"]):
			return false
		inv.take_slot(slot, 1)
		inv.add(str(old["id"]), int(old["count"]))
		eq.set_slot(idx, def.id, 1)
	server_changed(inv.inventory_id)
	server_changed(eq.inventory_id)
	return true


## Take off the item in equipment slot `equip_slot_index` (needs room in the inventory).
func request_unequip(equip_slot_index: int) -> void:
	_srv_unequip.rpc_id(1, equip_slot_index)


@rpc("any_peer", "call_local", "reliable")
func _srv_unequip(equip_slot_index: int) -> void:
	if is_server():
		server_unequip(sender_key(), equip_slot_index)


func server_unequip(key: String, equip_slot_index: int) -> bool:
	var inv := get_player_inventory(key)
	var eq := get_inventory(equip_inv_id(key))
	if inv == null or eq == null:
		return false
	var s := eq.get_slot(equip_slot_index)
	if s.is_empty():
		return false
	var item_id := str(s["id"])
	if inv.space_for(item_id) < int(s["count"]):
		return false
	inv.add(item_id, int(s["count"]))
	eq.set_slot(equip_slot_index, "", 0)
	server_changed(inv.inventory_id)
	server_changed(eq.inventory_id)
	return true


## Drop `count` (-1 = all) items from a slot of an accessible inventory onto the ground in front of the player.
func request_drop(inventory_id: String, slot: int, count: int = -1) -> void:
	_srv_drop.rpc_id(1, inventory_id, slot, count)


@rpc("any_peer", "call_local", "reliable")
func _srv_drop(inventory_id: String, slot: int, count: int) -> void:
	if not is_server():
		return
	var peer := sender_peer()
	if not _can_access(peer, inventory_id):
		return
	var player := _player_node(peer)
	var inv := get_inventory(inventory_id)
	if player == null or inv == null or inventory_id.begins_with("machine:"):
		return
	var s := inv.get_slot(slot)
	if s.is_empty() or count == 0:
		return
	var taken := inv.take_slot(slot, count)
	server_changed(inventory_id)
	server_spawn_pickup(str(taken["id"]), int(taken["count"]), _drop_position(player))


## Split half of a stack into the first empty slot of the same inventory.
func request_split(inventory_id: String, slot: int) -> void:
	_srv_split.rpc_id(1, inventory_id, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_split(inventory_id: String, slot: int) -> void:
	if not is_server() or not _can_access(sender_peer(), inventory_id):
		return
	var inv := get_inventory(inventory_id)
	if inv == null:
		return
	var s := inv.get_slot(slot)
	if s.is_empty() or int(s["count"]) < 2:
		return
	for i in inv.size():
		if i != slot and inv.is_slot_empty(i) and _accepts(inventory_id, i, str(s["id"])):
			var half := int(s["count"]) / 2
			inv.take_slot(slot, half)
			inv.set_slot(i, str(s["id"]), half)
			server_changed(inventory_id)
			return


## Shift-click: player inventory -> the open container (or equip if none), anything else -> player inventory.
func request_quick_move(inventory_id: String, slot: int) -> void:
	_srv_quick_move.rpc_id(1, inventory_id, slot)


@rpc("any_peer", "call_local", "reliable")
func _srv_quick_move(inventory_id: String, slot: int) -> void:
	if not is_server():
		return
	var peer := sender_peer()
	if not _can_access(peer, inventory_id):
		return
	var key := world.session.get_player_key(peer)
	var src := get_inventory(inventory_id)
	if src == null:
		return
	var s := src.get_slot(slot)
	if s.is_empty():
		return
	var item_id := str(s["id"])
	var target := ""
	if inventory_id == player_inv_id(key):
		target = _current_open_container(peer)
		if target == "":
			server_equip(key, slot)
			return
	else:
		target = player_inv_id(key)
	var dst := get_inventory(target)
	var left := dst.add(item_id, int(s["count"]))
	var moved := int(s["count"]) - left
	if moved <= 0:
		return
	src.take_slot(slot, moved)
	server_changed(inventory_id)
	server_changed(target)


## Container screen bulk actions: "take_all" (container -> backpack) or "deposit" (every backpack
## stack, hotbar excluded, whose item the container already holds).
func request_transfer_all(container_id: String, mode: String) -> void:
	_srv_transfer_all.rpc_id(1, container_id, mode)


@rpc("any_peer", "call_local", "reliable")
func _srv_transfer_all(container_id: String, mode: String) -> void:
	if not is_server():
		return
	var peer := sender_peer()
	server_transfer_all(world.session.get_player_key(peer), peer, container_id, mode)


## Server: validated bulk transfer between a player's backpack and an open container in reach.
## Returns the number of items moved.
func server_transfer_all(key: String, peer: int, container_id: String, mode: String) -> int:
	var inv_id := player_inv_id(key)
	if container_id == inv_id or container_id.begins_with("equip:") or not _can_access(peer, container_id):
		return 0
	var container := get_inventory(container_id)
	var backpack := get_inventory(inv_id)
	if container == null or backpack == null:
		return 0
	var moved := 0
	match mode:
		"take_all":
			for i in container.size():
				moved += _move_stack(container, i, backpack)
		"deposit":
			if not _accepts(container_id, 0, ""):
				return 0
			for i in range(hotbar_slots, backpack.size()):
				var s := backpack.get_slot(i)
				if not s.is_empty() and container.count_of(str(s["id"])) > 0:
					moved += _move_stack(backpack, i, container)
	if moved > 0:
		server_changed(container_id)
		server_changed(inv_id)
	return moved


## Sort a backpack (hotbar left alone) or an open storage container: merge stacks, group by category.
func request_sort(inventory_id: String) -> void:
	_srv_sort.rpc_id(1, inventory_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_sort(inventory_id: String) -> void:
	if not is_server():
		return
	server_sort(sender_peer(), inventory_id)


func server_sort(peer: int, inventory_id: String) -> bool:
	var inv := get_inventory(inventory_id)
	if inv == null or inventory_id.begins_with("equip:") or inventory_id.begins_with("machine:") \
			or not _can_access(peer, inventory_id):
		return false
	var own := inventory_id == player_inv_id(world.session.get_player_key(peer))
	inv.sort_range(hotbar_slots if own else 0, inv.size(), sort_key)
	server_changed(inventory_id)
	return true


## Sort order for an item: category, then display name.
static func sort_key(item_id: String) -> String:
	var def := Content.get_item(item_id)
	if def == null:
		return "9|" + item_id
	return "%d|%s" % [int(def.category), def.display_name.to_lower()]


func _move_stack(src: Inventory, slot: int, dst: Inventory) -> int:
	var s := src.get_slot(slot)
	if s.is_empty():
		return 0
	var n := int(s["count"]) - dst.add(str(s["id"]), int(s["count"]))
	if n > 0:
		src.take_slot(slot, n)
	return n


## Most recently opened container of `peer` that still exists, is in reach and accepts deposits.
func _current_open_container(peer: int) -> String:
	var stack: Array = _open_by_peer.get(peer, [])
	for i in range(stack.size() - 1, -1, -1):
		var id := str(stack[i])
		if inventories.has(id) and _accepts(id, 0, "") and _can_access(peer, id):
			return id
	return ""


# --- Pickups --------------------------------------------------------------------------------------------

## Server: drop a stack (split into max_stack sized pickups) at `pos`. Returns the first pickup entity id.
func server_spawn_pickup(item_id: String, count: int, pos: Vector3) -> int:
	if not is_server() or count <= 0 or not Content.has_item(item_id):
		return 0
	var stack := Content.get_item(item_id).max_stack
	var first := 0
	var left := count
	while left > 0:
		var n := mini(left, stack)
		var id := _spawn_pickup_node(item_id, n, pos)
		if first == 0:
			first = id
		left -= n
	return first


func _spawn_pickup_node(item_id: String, count: int, pos: Vector3) -> int:
	var id := world.new_entity_id()
	var spawner: MultiplayerSpawner = pickup_container.get_meta("spawner")
	spawner.spawn({"id": id, "item": item_id, "count": count, "pos": pos})
	_pickup_order.append(id)
	while _pickup_order.size() > max_pickups:
		_remove_pickup(_pickup_order[0])
	return id


func _spawn_pickup(data: Variant) -> Node:
	var d: Dictionary = data
	var p := ItemPickup.new()
	var id := int(d["id"])
	SeedGenes.ensure(str(d["item"]))
	p.setup(id, str(d["item"]), int(d["count"]), d["pos"], request_pickup)
	_pickup_nodes[id] = p
	p.tree_exiting.connect(func() -> void: _pickup_nodes.erase(id))
	return p


func _remove_pickup(entity_id: int) -> void:
	_pickup_order.erase(entity_id)
	var p: ItemPickup = _pickup_nodes.get(entity_id)
	if p:
		_pickup_nodes.erase(entity_id)
		p.queue_free()


func get_pickup_ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for id: int in _pickup_nodes:
		out.append(id)
	return out


## {"item": String, "count": int, "pos": Vector3} or {} for an unknown pickup.
func get_pickup_info(entity_id: int) -> Dictionary:
	var p: ItemPickup = _pickup_nodes.get(entity_id)
	return {} if p == null else {"item": p.item_id, "count": p.count, "pos": p.position}


## Client: pick up a world pickup (called by its Interactable).
func request_pickup(entity_id: int) -> void:
	_srv_pickup.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_pickup(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var p: ItemPickup = _pickup_nodes.get(entity_id)
	var player := _player_node(sender_peer())
	if key == "" or p == null or player == null or not _pickup_order.has(entity_id):
		return
	if player.global_position.distance_to(p.position) > pickup_reach:
		return
	var item_id := p.item_id
	var count := p.count
	var left := server_give(key, item_id, count, false)
	if left >= count:
		return
	var pos := p.position
	_remove_pickup(entity_id)
	if left > 0:
		_spawn_pickup_node(item_id, left, pos)


func _drop_position(player: Player) -> Vector3:
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.001 else Vector3.FORWARD
	var p := player.global_position + fwd * drop_distance
	var ground := world.get_height(p.x, p.z)
	p.y = (player.global_position.y if player.global_position.y - ground > drop_structure_threshold else ground) + drop_lift
	return p


## Consume the item in a slot of the caller's inventory (food, water, O2 canister...).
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
	item_consumed.emit(key, def.id)
