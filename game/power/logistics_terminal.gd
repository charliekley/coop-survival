class_name LogisticsTerminal
extends StationGeometry
## Searches, fetches from and files into every connected storage crate.
##
## Connected = any StorageMachine on this terminal's power network, or within BuildService.FINISH_RADIUS
## (24 m, the Base Console's storage range). The escape pod's own locker is left out, as on the console.
##
## Clients poll with {"action": "sync", "rev"} through PowerService.request_configure (sender and reach
## are checked there); the host answers only when its stock changed since `rev`. Every take/store runs in
## one host call against the live inventories, so two players can never move the same item twice.

## Local client: a new stock snapshot (see _build_stock).
signal stock_received(stock: Dictionary)
## Local client: outcome of the last take/store. `good` is false when nothing moved.
signal result_received(text: String, good: bool)

const MAX_REQUEST := 9999
static var _frame: ArrayMesh
static var _gantry: ArrayMesh

var _stock: Dictionary = {"rev": 0, "crates": PackedInt32Array(), "items": {}}
var _dirty := true
var _arm: MeshInstance3D
var _phase := 0.0
## Client: seconds of fast gantry motion left after a transfer.
var _busy := 0.0


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	if is_server():
		world.inventory.inventory_changed.connect(_on_inventory_changed)
		world.power.networks_changed.connect(_mark_dirty)


func _on_inventory_changed(id: String) -> void:
	if id.begins_with("container:"):
		_dirty = true


func _mark_dirty() -> void:
	_dirty = true


func _on_interacted(_player: Player) -> void:
	if world != null:
		world.request_ui("logistics", {"terminal": entity_id})


func pre_tick(_delta: float) -> void:
	_wants_power = true


func machine_tick(_delta: float) -> void:
	set_status("Storage index online" if powered else "Requires %.0f W" % -machine_def.power)


# --- Connected crates (host) ------------------------------------------------------------------------

## Connected crates, nearest first. Asked again for every request: crates come and go.
func connected_crates() -> Array[StorageMachine]:
	var out: Array[StorageMachine] = []
	if world == null or world.power == null:
		return out
	var wired: Dictionary = {}
	for m: Machine in world.power.get_network_machines(self):
		wired[m] = true
	var reach_sq := BuildService.FINISH_RADIUS * BuildService.FINISH_RADIUS
	var keyed: Array = []
	for m: Machine in world.power.get_machines():
		if not m is StorageMachine or m.is_queued_for_deletion():
			continue
		var d := m.global_position.distance_squared_to(global_position)
		if d > reach_sq and not wired.has(m):
			continue
		if world.building.get_piece_owner(m.entity_id) == world.building.config.pod_owner:
			continue
		if world.inventory.get_inventory(m.get_input_inventory_id()) != null:
			keyed.append([d, m.entity_id, m])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for k: Array in keyed:
		out.append(k[2] as StorageMachine)
	return out


## {"rev", "crates": [entity, used slots, slots, ...], "items": {item: [crate entity, count, ...]}}.
## Rebuilt only after a crate or the network changed; the revision moves only if the content did.
func get_stock() -> Dictionary:
	if not _dirty:
		return _stock
	_dirty = false
	var crates := PackedInt32Array()
	var items: Dictionary = {}
	for m: StorageMachine in connected_crates():
		var inv := world.inventory.get_inventory(m.get_input_inventory_id())
		var counts := inv.to_counts()
		var used := 0
		for i in inv.size():
			if not inv.is_slot_empty(i):
				used += 1
		crates.append_array(PackedInt32Array([m.entity_id, used, inv.size()]))
		for id: String in counts:
			var where: PackedInt32Array = items.get(id, PackedInt32Array())
			where.append(m.entity_id)
			where.append(int(counts[id]))
			items[id] = where
	if crates != _stock["crates"] or items != _stock["items"]:
		_stock = {"rev": int(_stock["rev"]) + 1, "crates": crates, "items": items}
	return _stock


static func total_of(stock: Dictionary, item_id: String) -> int:
	var where: PackedInt32Array = (stock.get("items", {}) as Dictionary).get(item_id, PackedInt32Array())
	var sum := 0
	for i in range(1, where.size(), 2):
		sum += where[i]
	return sum


# --- Requests (host) --------------------------------------------------------------------------------

func server_configure(key: String, request: Dictionary) -> String:
	if not is_server():
		return "Terminal unavailable"
	var peer := world.power.peer_for_key(key)
	if peer <= 0:
		return "Unknown operator"
	var action: Variant = request.get("action")
	if not action is String:
		return "Unknown operation"
	if not powered:
		if action != "sync":
			_result.rpc_id(peer, "No power: nothing was moved", false)
		return ""
	if action == "sync":
		var known: Variant = request.get("rev", -1)
		if not known is int or int(known) != int(get_stock()["rev"]):
			_receive_stock.rpc_id(peer, _stock)
		return ""
	if world.survival.is_dead(key):
		return "Terminal unavailable"
	var item: Variant = request.get("item", "")
	if not item is String:
		return "Unknown item"
	var moved := 0
	var text := ""
	match action:
		"take":
			var count: Variant = request.get("count", 0)
			if not count is int or int(count) <= 0:
				return "Invalid amount"
			var wanted := mini(int(count), MAX_REQUEST)
			moved = server_take(key, item, wanted)
			text = _take_text(key, item, wanted, moved)
		"store":
			moved = server_store(key, item)
			text = "Stored %d %s" % [moved, Content.item_name(item)] if moved > 0 else "No room in the connected crates"
		"deposit":
			moved = server_store(key, "")
			text = "Stored %d items" % moved if moved > 0 else "Nothing in your backpack matches a crate with room"
		_:
			return "Unknown operation"
	_result.rpc_id(peer, text, moved > 0)
	_receive_stock.rpc_id(peer, get_stock())
	return ""


func _take_text(key: String, item: String, wanted: int, moved: int) -> String:
	var label := Content.item_name(item)
	if moved >= wanted:
		return "Took %d %s" % [moved, label]
	var pack := world.inventory.get_player_inventory(key)
	var full := pack != null and pack.space_for(item) <= 0
	if moved <= 0:
		return "Backpack full" if full else "%s is no longer in storage" % label
	return "Took %d %s: %s" % [moved, label, "backpack full" if full else "that was all of it"]


## Host: move up to `count` of `item` from the connected crates into `key`'s inventory. Returns how many
## moved. The amount is limited by what is stored and what fits before anything is removed.
func server_take(key: String, item: String, count: int) -> int:
	var pack := world.inventory.get_player_inventory(key)
	if pack == null or count <= 0 or not Content.has_item(item):
		return 0
	var left := mini(count, pack.space_for(item))
	var moved := 0
	for m: StorageMachine in connected_crates():
		if left <= 0:
			break
		var inv := world.inventory.get_inventory(m.get_input_inventory_id())
		var got := inv.remove(item, left)
		if got <= 0:
			continue
		# space_for() said it fits. Should that ever be wrong, the rest goes back where it came from.
		var refused := world.inventory.server_give(key, item, got, false)
		if refused > 0:
			inv.add(item, refused)
		world.inventory.server_changed(inv.inventory_id)
		moved += got - refused
		left -= got
		if refused > 0:
			break
	return moved


## Host: file backpack stacks (the hotbar stays) into the connected crates: crates that already hold the
## item first, then free space elsewhere. `item` "" = every stack whose item is stored somewhere already.
func server_store(key: String, item: String) -> int:
	var pack := world.inventory.get_player_inventory(key)
	if pack == null:
		return 0
	var invs: Array[Inventory] = []
	for m: StorageMachine in connected_crates():
		invs.append(world.inventory.get_inventory(m.get_input_inventory_id()))
	var stored: Dictionary = {}
	if item == "":
		for inv: Inventory in invs:
			stored.merge(inv.to_counts())
	var touched: Dictionary = {}
	var moved := 0
	for i in range(world.inventory.hotbar_slots, pack.size()):
		var s := pack.get_slot(i)
		if s.is_empty():
			continue
		var id := str(s["id"])
		if id != item if item != "" else not stored.has(id):
			continue
		var count := int(s["count"])
		var left := count
		for matching: bool in [true, false]:
			for inv: Inventory in invs:
				if left <= 0:
					break
				if (inv.count_of(id) > 0) != matching:
					continue
				var rest := inv.add(id, left)
				if rest < left:
					touched[inv.inventory_id] = true
				left = rest
		if left < count:
			pack.take_slot(i, count - left)
			moved += count - left
	for id: String in touched:
		world.inventory.server_changed(id)
	if moved > 0:
		world.inventory.server_changed(pack.inventory_id)
	return moved


# --- Replies (client) -------------------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _receive_stock(stock: Dictionary) -> void:
	for id: String in stock.get("items", {}):
		SeedGenes.ensure(id)  # a friend's bred seed may never have reached this peer's own inventory
	stock_received.emit(stock)


@rpc("authority", "call_local", "reliable")
func _result(text: String, good: bool) -> void:
	if good:
		_busy = 1.6
	result_received.emit(text, good)


# --- Model ------------------------------------------------------------------------------------------

func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _frame == null:
		_make_model()
	var body := MeshInstance3D.new()
	body.mesh = _frame
	add_child(body)
	_arm = MeshInstance3D.new()
	_arm.mesh = _gantry
	add_child(_arm)
	set_process(true)


## The little picker runs along the model warehouse under the screen; quick after a transfer.
func _process(delta: float) -> void:
	if not powered or _arm == null:
		return
	var dt := visual_step(delta)
	if dt <= 0.0:
		return
	_busy = maxf(0.0, _busy - dt)
	_phase = fmod(_phase + dt * (3.4 if _busy > 0.0 else 0.55), TAU)
	_arm.position.x = 0.36 * sin(_phase)
	_arm.position.y = 0.09 * sin(_phase * 2.0)


func _make_model() -> void:
	_begin()
	# Plinth and cabinet with an open model warehouse: a rack of little crates behind a picker rail.
	_bar(Vector3(0, .07, 0), Vector3(1.62, .14, .86), FRAME)
	_bar(Vector3(0, .17, 0), Vector3(1.5, .07, .76), STEEL)
	_bar(Vector3(0, .56, -.24), Vector3(1.4, .74, .26), FRAME)
	for side: float in [-1.0, 1.0]:
		_bar(Vector3(.7 * side, .58, .03), Vector3(.14, .78, .74), PORCELAIN)
		_bar(Vector3(.7 * side, .27, .405), Vector3(.12, .09, .02), SIGNAL)
		_bar(Vector3(.773 * side, .62, .03), Vector3(.012, .46, .5), STEEL)
		for i in 4:
			_bar(Vector3(.782 * side, .47 + i * .1, .03), Vector3(.01, .035, .4), FRAME)
	for row in 3:
		var y := .29 + row * .215
		_bar(Vector3(0, y - .055, -.02), Vector3(1.26, .022, .24), STEEL)
		for i in 7:
			if (row * 3 + i) % 5 == 4:
				continue
			var x := -.51 + i * .17
			var tint: Color = [SIGNAL, PORCELAIN, STEEL][(i + row * 2) % 3]
			_bar(Vector3(x, y + .025, -.03), Vector3(.125, .115, .17), tint)
			_bar(Vector3(x, y + .078, -.03), Vector3(.135, .018, .18), FRAME)
			_bar(Vector3(x, y + .02, .058), Vector3(.05, .022, .008), MINT if (i + row) % 4 == 0 else FRAME)
	_bar(Vector3(0, .925, .24), Vector3(1.26, .03, .05), STEEL)
	_bar(Vector3(0, .215, .24), Vector3(1.26, .03, .05), STEEL)
	# Sloped console deck with keys.
	var tilt := Basis(Vector3.RIGHT, .32)
	var deck := Vector3(0, 1.02, .2)
	_slab(deck, Vector3(1.6, .1, .5), PORCELAIN, tilt)
	_slab(deck + tilt * Vector3(-.16, .055, .02), Vector3(1.0, .02, .34), FRAME, tilt)
	for i in 10:
		for j in 3:
			_slab(deck + tilt * Vector3(-.58 + i * .093, .07, -.08 + j * .1), Vector3(.074, .022, .072), SIGNAL if i == 9 and j == 2 else STEEL, tilt)
	_slab(deck + tilt * Vector3(.58, .06, .02), Vector3(.28, .025, .3), STEEL, tilt)
	_slab(deck + tilt * Vector3(.58, .078, .02), Vector3(.2, .018, .22), LENS, tilt)
	# Wide recessed display on two posts.
	for side: float in [-1.0, 1.0]:
		_bar(Vector3(.52 * side, 1.12, -.2), Vector3(.11, .42, .12), STEEL)
	_bar(Vector3(0, 1.66, -.2), Vector3(1.66, .82, .16), FRAME)
	for y: float in [1.255, 2.065]:
		_bar(Vector3(0, y, -.17), Vector3(1.72, .06, .26), PORCELAIN)
	for side: float in [-1.0, 1.0]:
		_bar(Vector3(.83 * side, 1.66, -.17), Vector3(.06, .8, .26), PORCELAIN)
		_bar(Vector3(.83 * side, 1.95, -.035), Vector3(.064, .12, .02), SIGNAL)
	_bar(Vector3(0, 1.66, -.115), Vector3(1.58, .74, .02), Color("061d2b"))
	# On screen: a stock grid on the left, crate fill bars on the right.
	for row in 4:
		for i in 6:
			var c := MINT.darkened(.35) if (row * 7 + i * 3) % 5 else SIGNAL
			_bar(Vector3(-.67 + i * .13, 1.42 + row * .145, -.102), Vector3(.1, .1, .006), Color("123848"))
			_bar(Vector3(-.67 + i * .13, 1.405 + row * .145, -.098), Vector3(.05, .045, .006), c)
	_bar(Vector3(.13, 1.63, -.102), Vector3(.008, .6, .006), STEEL)
	for i in 7:
		var fill := .16 + .36 * absf(sin(i * 1.9 + .6))
		_bar(Vector3(.45, 1.41 + i * .075, -.102), Vector3(.54, .034, .006), Color("123848"))
		_bar(Vector3(.18 + fill * .5, 1.41 + i * .075, -.098), Vector3(fill, .034, .006), LENS if i % 3 else MINT)
	# Antenna fin: this talks to the crates.
	_bar(Vector3(.62, 2.2, -.2), Vector3(.035, .24, .035), STEEL)
	_bar(Vector3(.62, 2.33, -.2), Vector3(.22, .035, .06), SIGNAL)
	_frame = _end()
	_begin()
	_bar(Vector3(0, .57, .24), Vector3(.05, .7, .035), SIGNAL)
	_bar(Vector3(0, .57, .2), Vector3(.17, .09, .1), PORCELAIN)
	_bar(Vector3(0, .57, .255), Vector3(.09, .035, .012), MINT)
	for side: float in [-1.0, 1.0]:
		_bar(Vector3(.065 * side, .57, .13), Vector3(.022, .06, .11), STEEL)
	_gantry = _end()


func _slab(pos: Vector3, size: Vector3, tint: Color, turn: Basis) -> void:
	var m := BoxMesh.new()
	m.size = size
	_part(m, pos, tint, turn)


static func clear_cache() -> void:
	_frame = null
	_gantry = null
