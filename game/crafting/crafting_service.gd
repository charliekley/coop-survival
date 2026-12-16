class_name CraftingService
extends WorldService
## Recipes: personal ("hand") crafting and station crafting (fabricator, smelter...).
## OWNER: agent C (crafting/unlocks).
##
## Per-player craft queue on the server. Inputs are taken when a craft is queued, outputs are given
## after `craft_time` (jobs run one after another). A finished job whose outputs do not fit waits at
## the head of the queue until there is room. Queues are saved. Owners get a mirror of their queue
## (`get_queue`) and the three signals; the server emits the signals for every player.
##
## Signals: `craft_started` = a craft was accepted into the queue (duration = craft_time),
## `craft_finished` = outputs were delivered, `craft_failed` = a request was refused (reason text).
##
## Fabrication prints: while the head job of a queue was ordered at a station entity (fabricator, pod
## workbench) the host announces it to every peer as a print (`prints`: station entity -> recipe, player,
## duration, elapsed). The station draws the item being printed (FabricationPrint); late joiners get the
## running prints in `on_peer_ready`. Delivery stays exactly as above: the job completes host-side.
##
## Station crafts (fabricator...) draw inputs from the backpack first, then from storage crates within
## `config.station_storage_radius` of the station. Clients see those crate totals through
## `request_station_stock(entity_id)` -> `station_stock` / `station_stock_received`.

signal craft_started(player_key: String, recipe_id: String, duration: float)
signal craft_finished(player_key: String, recipe_id: String)
signal craft_failed(player_key: String, recipe_id: String, reason: String)
## Owner (and server): the queue of `player_key` changed.
signal queue_changed(player_key: String)
## Requesting peer: item totals in the storage crates around station `entity_id` (and how many crates).
signal station_stock_received(entity_id: int, counts: Dictionary, crates: int)

## A station started printing the head job of a queue (`recipe_id`, seconds); `print_finished` = it was
## delivered (the print pops). Emitted on every peer.
signal print_started(station_entity_id: int, recipe_id: String)
signal print_finished(station_entity_id: int, recipe_id: String)

const EVENT_STARTED := "started"
const EVENT_FINISHED := "finished"
const EVENT_FAILED := "failed"
const HAND_STATION := "hand"
const POD_STATION := "pod_fabricator"
const FULL_STATION := "fabricator"
const STATION_TIERS := {HAND_STATION: 0, POD_STATION: 1, FULL_STATION: 2}
const MSEC_PER_S := 1000.0

var config: CraftingConfig = CraftingConfig.load_default()
## player_key -> Array[Dictionary] {"recipe": String, "duration": float, "remaining": float}.
## Authoritative on the server; on clients only the local player's queue (mirror).
var queues: Dictionary = {}
# Session-local handles keep a late cancel from targeting the next identical job.
var _job_serial := 0
## Local, session-only HUD bookmark.
var pinned_recipe := ""


## Client mirror of the last stock answer: {"entity_id": int, "counts": {item: n}, "crates": int}.
var station_stock: Dictionary = {}
## station entity id -> {"recipe": String, "player_key": String, "duration": float, "elapsed": float,
## "at": int (local msec when `elapsed` was true)}. Same on host and clients.
var prints: Dictionary = {}


func _next_job() -> int:
	_job_serial += 1
	return _job_serial


func get_save_key() -> String:
	return "crafting"


func serialize() -> Dictionary:
	return {"queues": queues.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	queues.clear()
	var saved: Dictionary = data.get("queues", {})
	for key: String in saved:
		var jobs: Array = []
		for j: Variant in saved[key]:
			var d: Dictionary = j
			if Content.has_recipe(str(d.get("recipe", ""))):
				jobs.append({"ticket": _next_job(), "recipe": str(d["recipe"]), "duration": float(d.get("duration", 1.0)),
					"remaining": float(d.get("remaining", 0.0)),
					"station_entity": int(d.get("station_entity", 0)),
					"paid": d.get("paid", Content.get_recipe(str(d.recipe)).inputs),
					"result": d.get("result", Content.get_recipe(str(d.recipe)).outputs)})
		if not jobs.is_empty():
			queues[key] = jobs


func on_peer_ready(info: PlayerInfo) -> void:
	_send_queue(info.player_key)
	if info.peer_id != multiplayer.get_unique_id():
		for station_id: int in prints:
			var pr: Dictionary = prints[station_id]
			_rpc_print.rpc_id(info.peer_id, station_id, str(pr["recipe"]), str(pr["player_key"]),
				float(pr["duration"]), get_print_elapsed(station_id))


## Seconds the print at a station has been running (0 if none).
func get_print_elapsed(station_entity_id: int) -> float:
	var pr: Dictionary = prints.get(station_entity_id, {})
	if pr.is_empty():
		return 0.0
	var run := float(pr["elapsed"]) + float(Time.get_ticks_msec() - int(pr["at"])) / MSEC_PER_S
	return clampf(run, 0.0, float(pr["duration"]))


## 0..1 progress of the print at a station, -1 when it prints nothing.
func get_print_progress(station_entity_id: int) -> float:
	var pr: Dictionary = prints.get(station_entity_id, {})
	if pr.is_empty():
		return -1.0
	var d := float(pr["duration"])
	return 1.0 if d <= 0.0 else get_print_elapsed(station_entity_id) / d


# --- Queries -------------------------------------------------------------------------------------

## The queued jobs of a player (server: any player, client: the local player only).
func get_queue(player_key: String) -> Array:
	return queues.get(player_key, [])


## Recipe.station is the minimum tier. Cookers, smelters and labs stay separate.
static func supports(station: String, required: String) -> bool:
	if station == required:
		return true
	return STATION_TIERS.has(station) and STATION_TIERS.has(required) and int(STATION_TIERS[station]) >= int(STATION_TIERS[required])


func duration(recipe: RecipeDef, station: String) -> float:
	if station == FULL_STATION and recipe.station in [POD_STATION, HAND_STATION]:
		return recipe.craft_time * config.basic_time_scale
	return recipe.craft_time


## Recipes for a station that this player has unlocked.
func get_available_recipes(player_key: String, station: String) -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	for r: RecipeDef in Content.recipes.values():
		if supports(station, r.station) and world.unlocks.is_recipe_unlocked(player_key, r.id):
			out.append(r)
	out.sort_custom(func(a: RecipeDef, b: RecipeDef) -> bool: return a.id < b.id)
	return out


## Works on server and on the owning client (uses mirrors). "" = OK, else a reason.
## `station` is the station id of where the player crafts ("hand", "fabricator"...).
func check_craft(player_key: String, recipe_id: String, station: String = HAND_STATION, station_entity_id: int = 0) -> String:
	var recipe := Content.get_recipe(recipe_id)
	if recipe == null:
		return "Unknown recipe"
	if not world.unlocks.is_recipe_unlocked(player_key, recipe_id):
		return "Recipe locked"
	if not supports(station, recipe.station):
		if recipe.station == POD_STATION:
			return "Use the damaged fabricator in the pod or a full fabricator"
		return "Needs a %s" % recipe.station
	if get_queue(player_key).size() >= config.max_queue:
		return "Craft queue full"
	if world.inventory.get_player_inventory(player_key) == null:
		return "Missing materials"
	var sources := get_craft_sources(player_key, station_entity_id)
	for k: Variant in recipe.inputs:
		if _count_in(sources, str(k)) < int(recipe.inputs[k]):
			return "Missing materials"
	return ""


## Server: inventories a craft may draw from: the backpack first, then (for a station entity) the
## storage crates within `config.station_storage_radius` of it, nearest first.
func get_craft_sources(player_key: String, station_entity_id: int = 0) -> Array[Inventory]:
	var out: Array[Inventory] = []
	var inv := world.inventory.get_player_inventory(player_key)
	if inv != null:
		out.append(inv)
	out.append_array(_nearby_crates(station_entity_id))
	return out


func _nearby_crates(station_entity_id: int) -> Array[Inventory]:
	var out: Array[Inventory] = []
	if station_entity_id <= 0 or world.building == null:
		return out
	var station := world.building.get_piece_node(station_entity_id)
	if station == null:
		return out
	var here := station.global_position
	var found: Array[Dictionary] = []
	for piece_id: String in config.storage_piece_ids:
		found.append_array(world.building.get_pieces_of(piece_id))
	found = found.filter(func(e: Dictionary) -> bool: return (e["pos"] as Vector3).distance_to(here) <= config.station_storage_radius)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["pos"] as Vector3).distance_to(here) < (b["pos"] as Vector3).distance_to(here))
	for e: Dictionary in found:
		var crate := world.inventory.get_inventory(InventoryService.container_inv_id(int(e["id"])))
		if crate != null:
			out.append(crate)
	return out


static func _count_in(sources: Array[Inventory], item_id: String) -> int:
	var n := 0
	for inv: Inventory in sources:
		n += inv.count_of(item_id)
	return n


## Server: takes `items` from `sources` in order (all or nothing). False if they don't add up.
func _take_from(sources: Array[Inventory], items: Dictionary) -> bool:
	for k: Variant in items:
		if _count_in(sources, str(k)) < int(items[k]):
			return false
	for k: Variant in items:
		var left := int(items[k])
		for inv: Inventory in sources:
			if left <= 0:
				break
			var took := inv.remove(str(k), left)
			if took > 0:
				left -= took
				world.inventory.server_changed(inv.inventory_id)
	return true


# --- Client requests ------------------------------------------------------------------------------

func request_cancel(ticket: int) -> void:
	_srv_cancel.rpc_id(1, ticket)


@rpc("any_peer", "call_local", "reliable")
func _srv_cancel(ticket: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key != "":
		server_cancel(key, ticket)


func server_cancel(key: String, ticket: int) -> bool:
	if not is_server() or ticket <= 0:
		return false
	var jobs: Array = queues.get(key, [])
	for i in jobs.size():
		var job: Dictionary = jobs[i]
		if job.get("ticket", 0) != ticket:
			continue
		var recipe := Content.get_recipe(str(job.recipe))
		var inv := world.inventory.get_player_inventory(key)
		if recipe == null or inv == null:
			return false
		var paid: Dictionary = job.get("paid", recipe.inputs)
		if not inv.can_add_all(paid):
			_emit_event(key, EVENT_FAILED, recipe.id, "Make room in your backpack for the refund")
			return false
		jobs.remove_at(i)
		if jobs.is_empty():
			queues.erase(key)
		_end_print(key, job)
		for item: String in paid:
			world.inventory.server_give(key, item, int(paid[item]))
		_send_queue(key)
		return true
	return false


## Promote a waiting job without interrupting a print or changing its ticket.
func request_next(ticket: int) -> void:
	_srv_next.rpc_id(1, ticket)


@rpc("any_peer", "call_local", "reliable")
func _srv_next(ticket: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	var jobs: Array = queues.get(key, [])
	for i in range(2, jobs.size()):
		if jobs[i].ticket == ticket:
			var job: Dictionary = jobs.pop_at(i)
			jobs.insert(1, job)
			_send_queue(key)
			return


## Preview and authoritative planning use the same unlocked station recipes.
## Consume owned parts first, then synthesize missing ones. Keep batch surplus.
func plan_parts(key: String, id: String, station: String, stock: Callable) -> Dictionary:
	var target := Content.get_recipe(id)
	if target == null or not supports(station, target.station) or not world.unlocks.is_recipe_unlocked(key, id):
		return {}
	var routes := {}
	for recipe in get_available_recipes(key, station):
		if recipe.outputs.size() == 1 and recipe.id != id:
			var item: String = recipe.outputs.keys()[0]
			if not routes.has(item):
				routes[item] = []
			routes[item].append(recipe)
	var plan := {"paid": {}, "result": {}, "seconds":duration(target, station), "parts":[]}
	for item: String in target.inputs:
		if not _supply(item, int(target.inputs[item]), routes, stock, station, plan, []):
			return {}
	if plan.parts.is_empty():
		return {}
	for item: String in target.outputs:
		plan.result[item] = int(plan.result.get(item, 0)) + int(target.outputs[item])
	return plan


func _supply(item: String, amount: int, routes: Dictionary, stock: Callable, station: String, plan: Dictionary, path: Array) -> bool:
	var spare := mini(amount, int(plan.result.get(item, 0)))
	if spare > 0:
		amount -= spare
		plan.result[item] -= spare
		if plan.result[item] == 0:
			plan.result.erase(item)
	var used := int(plan.paid.get(item, 0))
	var take := mini(amount, int(stock.call(item)) - used)
	if take > 0:
		plan.paid[item] = used + take
		amount -= take
	if amount == 0:
		return true
	if path.has(item):
		return false
	for recipe: RecipeDef in routes.get(item, []):
		var batch := int(recipe.outputs[item])
		var runs := ceili(float(amount) / batch)
		var trial := plan.duplicate(true)
		var ok := true
		for part: String in recipe.inputs:
			if not _supply(part, runs * int(recipe.inputs[part]), routes, stock, station, trial, path + [item]):
				ok = false
				break
		if not ok:
			continue
		trial.seconds += runs * duration(recipe, station)
		trial.parts.append(recipe.id)
		if batch * runs > amount:
			trial.result[item] = int(trial.result.get(item, 0)) + batch * runs - amount
		plan.merge(trial, true)
		return true
	return false


func request_with_parts(id: String, entity: int, expected: Dictionary) -> void:
	_srv_parts.rpc_id(1, id, entity, expected)


@rpc("any_peer", "call_local", "reliable")
func _srv_parts(id: String, entity: int, expected: Dictionary) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or not Content.has_recipe(id):
		return
	var station := _resolve_station(key, id, entity)
	if station.begins_with("!"):
		_emit_event(key, EVENT_FAILED, id, station.substr(1))
		return
	if get_queue(key).size() >= config.max_queue:
		_emit_event(key, EVENT_FAILED, id, "Craft queue full")
		return
	var sources := get_craft_sources(key, entity)
	var stock := func(item: String) -> int: return _count_in(sources, item)
	var plan := plan_parts(key, id, station, stock)
	if plan.is_empty() or plan.paid != expected or not _take_from(sources, plan.paid):
		_emit_event(key, EVENT_FAILED, id, "Stock changed. Review materials again.")
		return
	_queue_job(key, id, entity, plan.seconds, plan.paid, plan.result)


## Client: craft a recipe `count` times. station_entity_id = 0 for hand crafting.
func request_craft(recipe_id: String, station_entity_id: int = 0, count: int = 1) -> void:
	_srv_craft.rpc_id(1, recipe_id, station_entity_id, count)


@rpc("any_peer", "call_local", "reliable")
func _srv_craft(recipe_id: String, station_entity_id: int, count: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "":
		return
	var station := _resolve_station(key, recipe_id, station_entity_id)
	if station.begins_with("!"):
		_emit_event(key, EVENT_FAILED, recipe_id, station.substr(1))
		return
	for i: int in clampi(count, 1, config.max_batch):
		var reason := server_enqueue(key, recipe_id, station, station_entity_id)
		if reason != "":
			_emit_event(key, EVENT_FAILED, recipe_id, reason)
			return


## Client: ask for the item totals in the storage crates around station `entity_id` (crafting UI).
func request_station_stock(entity_id: int) -> void:
	_srv_station_stock.rpc_id(1, entity_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_station_stock(entity_id: int) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or _resolve_station(key, "", entity_id).begins_with("!"):
		return
	var counts: Dictionary = {}
	var crates := _nearby_crates(entity_id)
	for inv: Inventory in crates:
		var c := inv.to_counts()
		for k: String in c:
			counts[k] = int(counts.get(k, 0)) + int(c[k])
	var peer := sender_peer()
	if peer != multiplayer.get_unique_id():
		_rpc_station_stock.rpc_id(peer, entity_id, counts, crates.size())
	else:
		_rpc_station_stock(entity_id, counts, crates.size())


@rpc("authority", "call_remote", "reliable")
func _rpc_station_stock(entity_id: int, counts: Dictionary, crates: int) -> void:
	station_stock = {"entity_id": entity_id, "counts": counts, "crates": crates}
	station_stock_received.emit(entity_id, counts, crates)


## Client: last known crate total of `item_id` around station `entity_id` (0 if unknown).
func get_station_stock(entity_id: int, item_id: String) -> int:
	if entity_id <= 0 or int(station_stock.get("entity_id", 0)) != entity_id:
		return 0
	return int((station_stock.get("counts", {}) as Dictionary).get(item_id, 0))


## Station id for a request, or "!<reason>" if the station entity is invalid / out of reach.
func _resolve_station(key: String, recipe_id: String, station_entity_id: int) -> String:
	if station_entity_id == 0:
		return HAND_STATION
	var node: Node3D = world.building.get_piece_node(station_entity_id)
	if node == null:
		return "!Station not found"
	var piece := Content.get_build_piece(str(node.get_meta("piece_id", "")))
	var machine := Content.get_machine(piece.machine_id) if piece else null
	if machine == null or machine.station == "":
		return "!Not a crafting station"
	var player := world.players.get_player_by_key(key)
	if player == null or player.global_position.distance_to(node.global_position) > config.station_reach:
		return "!Too far from the station"
	var recipe := Content.get_recipe(recipe_id)
	if recipe != null and not supports(machine.station, recipe.station):
		return "!Wrong station"
	return machine.station


# --- Server API ----------------------------------------------------------------------------------

## Server: validate and queue a craft (takes the inputs now). Returns "" on success.
func server_enqueue(player_key: String, recipe_id: String, station: String, station_entity_id: int = 0) -> String:
	var reason := check_craft(player_key, recipe_id, station, station_entity_id)
	if reason != "":
		return reason
	var recipe := Content.get_recipe(recipe_id)
	if not _take_from(get_craft_sources(player_key, station_entity_id), recipe.inputs):
		return "Missing materials"
	_queue_job(player_key, recipe_id, station_entity_id, duration(recipe, station), recipe.inputs, recipe.outputs)
	return ""


func _queue_job(player_key: String, recipe_id: String, station_entity_id: int, seconds: float, paid: Dictionary, result: Dictionary) -> void:
	var jobs: Array = queues.get(player_key, [])
	jobs.append({"paid": paid.duplicate(), "result": result.duplicate(), "ticket": _next_job(), "recipe": recipe_id, "duration": seconds, "remaining": seconds,
		"station_entity": station_entity_id})
	queues[player_key] = jobs
	_emit_event(player_key, EVENT_STARTED, recipe_id, "", seconds)
	_send_queue(player_key)


## Server: craft without a request or station entity, instantly (tests, bots). "" on success.
func server_craft(player_key: String, recipe_id: String, station: String = HAND_STATION) -> String:
	var reason := check_craft(player_key, recipe_id, station)
	if reason != "":
		return reason
	var recipe := Content.get_recipe(recipe_id)
	var inv := world.inventory.get_player_inventory(player_key)
	var after := inv.duplicate_inventory()
	after.remove_all(recipe.inputs)
	if not after.can_add_all(recipe.outputs):
		return "Inventory full"
	world.inventory.server_take(InventoryService.player_inv_id(player_key), recipe.inputs)
	_deliver(player_key, recipe)
	return ""


func _deliver(player_key: String, recipe: RecipeDef) -> void:
	_deliver_items(player_key, recipe, recipe.outputs)


func _deliver_items(player_key: String, recipe: RecipeDef, items: Dictionary) -> void:
	for item_id: String in items:
		world.inventory.server_give(player_key, item_id, int(items[item_id]))
	_emit_event(player_key, EVENT_FINISHED, recipe.id)


func _physics_process(delta: float) -> void:
	if not is_server() or queues.is_empty():
		return
	for key: String in queues.keys():
		var jobs: Array = queues[key]
		if jobs.is_empty():
			queues.erase(key)
			continue
		var job: Dictionary = jobs[0]
		_announce_print(key, job)
		job["remaining"] = maxf(0.0, float(job["remaining"]) - delta)
		if float(job["remaining"]) > 0.0:
			continue
		var recipe := Content.get_recipe(str(job["recipe"]))
		var inv := world.inventory.get_player_inventory(key)
		if recipe != null and (inv == null or not inv.can_add_all(job.get("result", recipe.outputs))):
			continue  # no room: wait at the head of the queue
		jobs.pop_front()
		_end_print(key, job)
		if jobs.is_empty():
			queues.erase(key)
		if recipe != null:
			_deliver_items(key, recipe, job.get("result", recipe.outputs))
		_send_queue(key)


## Server: the head job of `key` starts printing at its station (once; a station prints one thing).
func _announce_print(key: String, job: Dictionary) -> void:
	var station_id := int(job.get("station_entity", 0))
	if station_id <= 0 or job.get("printing", false) or prints.has(station_id):
		return
	job["printing"] = true
	var done := float(job["duration"]) - float(job["remaining"])
	_apply_print(station_id, str(job["recipe"]), key, float(job["duration"]), done)
	_rpc_print.rpc(station_id, str(job["recipe"]), key, float(job["duration"]), done)


## Server: the head job was delivered, its print pops.
func _end_print(key: String, job: Dictionary) -> void:
	var station_id := int(job.get("station_entity", 0))
	if not job.get("printing", false) or not prints.has(station_id):
		return
	var recipe_id := str(job["recipe"])
	_apply_print(station_id, recipe_id, key, 0.0, 0.0)
	_rpc_print.rpc(station_id, recipe_id, key, 0.0, 0.0)


func _apply_print(station_id: int, recipe_id: String, key: String, duration: float, elapsed: float) -> void:
	if duration > 0.0:
		prints[station_id] = {"recipe": recipe_id, "player_key": key, "duration": duration,
			"elapsed": elapsed, "at": Time.get_ticks_msec()}
		print_started.emit(station_id, recipe_id)
	else:
		prints.erase(station_id)
		print_finished.emit(station_id, recipe_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_print(station_id: int, recipe_id: String, key: String, duration: float, elapsed: float) -> void:
	_apply_print(station_id, recipe_id, key, duration, elapsed)


# --- Replication ---------------------------------------------------------------------------------

func _emit_event(player_key: String, kind: String, recipe_id: String, reason: String = "", duration: float = 0.0) -> void:
	_apply_event(player_key, kind, recipe_id, reason, duration)
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_event.rpc_id(peer, player_key, kind, recipe_id, reason, duration)


func _apply_event(player_key: String, kind: String, recipe_id: String, reason: String, duration: float) -> void:
	match kind:
		EVENT_STARTED:
			craft_started.emit(player_key, recipe_id, duration)
		EVENT_FINISHED:
			craft_finished.emit(player_key, recipe_id)
		EVENT_FAILED:
			craft_failed.emit(player_key, recipe_id, reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_event(player_key: String, kind: String, recipe_id: String, reason: String, duration: float) -> void:
	_apply_event(player_key, kind, recipe_id, reason, duration)


func _send_queue(player_key: String) -> void:
	queue_changed.emit(player_key)
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_queue.rpc_id(peer, player_key, get_queue(player_key))


@rpc("authority", "call_remote", "reliable")
func _rpc_queue(player_key: String, jobs: Array) -> void:
	queues[player_key] = jobs
	queue_changed.emit(player_key)
