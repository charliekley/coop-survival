class_name WreckService
extends WorldService
## Shared state of the wreck interior (WreckInterior): the power cell in the emergency lamp, the sealed
## suit-stores hatch and the three searchable lockers. Lives as `world.story.wreck` (child node "Wreck" of
## StoryService, which forwards the WorldService hooks and saves it under `story.wreck`), like DirectiveService.
##
## The hatch opens in two ways, so nobody can lock themselves out: any power cell seated in the socket (the
## lamp in the crew quarters holds one; taking it puts that light out), or a mining drill on the latch.
## Each find is handed out once per world, to whoever opens it.

signal wreck_changed

const POWER_ITEM := "power_cell"
const LOOT: Dictionary = {
	"quarters": {"rope": 1, "plant_fiber": 3, "ration_bar": 1},
	"galley": {"ration_bar": 2, "water_pouch": 2},
	"stores": {"o2_canister": 2, "medkit": 1, "circuit_board": 2, "copper_wire": 3},
}
const CUT_KIND := "pickaxe"
const CUT_TIER := 2
const CUT_HITS := 5
## Feet to target (m); a little more than the aim allows, for lag.
const REACH := 5.0
const MSG_SEALED := "Sealed. The socket beside it is empty; a drill could take the latch."
const MSG_NO_CELL := "The socket needs a charged power cell"
const MSG_TOOL := "The latch is hull alloy. It needs a drill."

var cell_taken: bool = false
var hatch_open: bool = false
## True when a cell opened the hatch (the stores have light then), false when it was cut.
var powered: bool = false
var cut_hits: int = 0
var searched: Array[String] = []

var _interior: WreckInterior
var _frame: Transform3D = Transform3D.IDENTITY


## Strong enough for hull alloy: a rock drill, not a pickaxe.
static func can_cut(item_id: String) -> bool:
	var def := Content.get_item(item_id) if item_id != "" else null
	return def != null and def.tool_kind == CUT_KIND and def.tool_tier >= CUT_TIER


func on_world_configured() -> void:
	if _interior != null:
		return
	_interior = world.environment.find_child(WreckInterior.NODE_NAME, true, false) as WreckInterior
	if _interior == null:
		return
	_frame = WreckInterior.frame(world.environment)
	for id: String in _interior.targets:
		(_interior.targets[id] as Interactable).interacted.connect(_on_interacted.bind(id))
	(_interior.targets["hatch"] as Interactable).used.connect(_on_hatch_used)
	for id: String in WreckInterior.SCANS:
		world.unlocks.register_scannable_instance(id, _frame * (WreckInterior.SCANS[id][0] as Vector3), id)
	world.register_shelter_provider(is_indoors)
	_show(false)


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		_rpc_state.rpc_id(info.peer_id, serialize(), false)


func serialize() -> Dictionary:
	return {"cell_taken": cell_taken, "hatch_open": hatch_open, "powered": powered, "cut": cut_hits, "searched": searched.duplicate()}


func deserialize(data: Dictionary) -> void:
	_read(data)
	_show(false)


func _read(data: Dictionary) -> void:
	cell_taken = bool(data.get("cell_taken", false))
	hatch_open = bool(data.get("hatch_open", false))
	powered = hatch_open and bool(data.get("powered", false))
	cut_hits = clampi(int(data.get("cut", 0)), 0, CUT_HITS)
	searched.clear()
	var ids: Variant = data.get("searched", [])
	if ids is Array:
		for id: Variant in ids:
			if LOOT.has(str(id)) and not searched.has(str(id)):
				searched.append(str(id))


func _show(animate: bool) -> void:
	if is_instance_valid(_interior):
		_interior.apply_state(cell_taken, hatch_open, powered, searched, animate)
	wreck_changed.emit()


## Shelter provider: inside one of the three rooms (the corridor is open to the weather at both ends).
func is_indoors(pos: Vector3) -> bool:
	return WreckInterior.in_rooms(_frame.affine_inverse() * pos)


# --- requests --------------------------------------------------------------------------------------------

func _on_interacted(_player: Player, id: String) -> void:
	request_use(id)


func _on_hatch_used(_player: Player, item_id: String) -> void:
	if can_cut(item_id):
		request_cut(item_id)


func request_use(id: String) -> void:
	_srv_use.rpc_id(1, id)


func request_cut(item_id: String) -> void:
	_srv_cut.rpc_id(1, item_id)


## The caller's key if they are alive and next to `id`, else "".
func _caller_at(id: String) -> String:
	var key := sender_key()
	if key == "" or _interior == null or not WreckInterior.TARGETS.has(id) or world.survival.is_dead(key):
		return ""
	var player := world.players.get_player_by_key(key)
	var at := _frame * (WreckInterior.TARGETS[id][0] as Vector3)
	return key if player != null and player.global_position.distance_to(at) <= REACH else ""


@rpc("any_peer", "call_local", "reliable")
func _srv_use(id: String) -> void:
	if not is_server():
		return
	var key := _caller_at(id)
	if key == "":
		return
	match id:
		"cell":
			if cell_taken:
				return
			cell_taken = true
			world.inventory.server_give(key, POWER_ITEM, 1)
		"socket":
			if hatch_open:
				return
			if not world.inventory.server_take(InventoryService.player_inv_id(key), {POWER_ITEM: 1}):
				_tell(key, MSG_NO_CELL)
				return
			hatch_open = true
			powered = true
		"hatch":
			if not hatch_open:
				_tell(key, MSG_SEALED)
			return
		_:
			if not LOOT.has(id) or searched.has(id) or (id == "stores" and not hatch_open):
				return
			searched.append(id)
			for item: String in LOOT[id]:
				world.inventory.server_give(key, item, int(LOOT[id][item]))
	_publish()


@rpc("any_peer", "call_local", "reliable")
func _srv_cut(item_id: String) -> void:
	if not is_server() or hatch_open:
		return
	var key := _caller_at("hatch")
	if key == "":
		return
	var inv := world.inventory.get_player_inventory(key)
	if not can_cut(item_id) or inv == null or inv.count_of(item_id) <= 0:
		_tell(key, MSG_TOOL)
		return
	cut_hits += 1
	if cut_hits >= CUT_HITS:
		hatch_open = true
	_rpc_cut.rpc()
	_publish()


func _publish() -> void:
	_rpc_state.rpc(serialize(), true)


@rpc("authority", "call_local", "reliable")
func _rpc_state(data: Dictionary, animate: bool) -> void:
	if not is_server():
		_read(data)
	_show(animate)


@rpc("authority", "call_local", "unreliable")
func _rpc_cut() -> void:
	if is_instance_valid(_interior):
		Sfx.play_3d(_interior, "gather_metal", _frame * (WreckInterior.TARGETS["hatch"][0] as Vector3))


func _tell(key: String, text: String) -> void:
	var peer := peer_for_key(key)
	if peer == multiplayer.get_unique_id():
		world.request_ui("message", {"text": text})
	elif peer > 0:
		_cl_message.rpc_id(peer, text)


@rpc("authority", "call_remote", "reliable")
func _cl_message(text: String) -> void:
	world.request_ui("message", {"text": text})
