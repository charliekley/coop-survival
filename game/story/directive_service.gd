class_name DirectiveService
extends WorldService
## The escape pod computer's "first 15 minutes" directive chain (data: `data/directives/`). Each player
## works through the steps in order; a step completes from a server event of its kind (leaving the air,
## an unlock, a scan, items received, a craft, eating/drinking, a log), never from the UI.
## OWNER: agent C (story). Lives as `world.story.directives` (child node "Directives" of StoryService,
## which forwards the WorldService hooks and saves it under `story.directives`).
##
## Server: per-player records keyed by player_key ({"done": [ids], "progress": {item: n}}) plus
## `team_done` for `shared` steps (done for everyone once anyone finishes them). Each change is sent to
## the owning client as a snapshot of its *effective* done list, so a client never needs team state.
## Late joiners and rejoiners get their snapshot in on_peer_ready.

## Server + owning client: a player's directive state changed (step done or progress counted).
signal directives_changed(player_key: String)
## Server + owning client: a step was completed (the HUD flashes it).
signal directive_completed(player_key: String, directive_id: String)

const SAVE_PLAYERS := "players"
const SAVE_TEAM := "team"

var chain: Array[DirectiveDef] = DirectiveChain.load_dir()
## player_key -> {"done": Array[String], "progress": Dictionary item -> int}.
## Server: authoritative (personal done only). Client: the local player's mirror (effective done).
var records: Dictionary = {}
## Server: ids of shared steps someone has completed.
var team_done: Array = []
var _connected: bool = false


# --- Persistence (forwarded by StoryService) -------------------------------------------------------

func serialize() -> Dictionary:
	return {SAVE_PLAYERS: records.duplicate(true), SAVE_TEAM: team_done.duplicate()}


func deserialize(data: Dictionary) -> void:
	records.clear()
	team_done.clear()
	var players: Dictionary = data.get(SAVE_PLAYERS, {})
	team_done = _known_ids(data.get(SAVE_TEAM, []))
	for key: String in players:
		var rec: Dictionary = players[key]
		records[key] = {"done": _known_ids(rec.get("done", [])), "progress": _int_dict(rec.get("progress", {}))}
		# Do not send established saves back through new introductory steps.
		var done: Array = records[key]["done"]
		if done.has("scan_fabricator") and not done.has("craft_scanner"):
			done.append("craft_scanner")
			# A teammate may have earned the final shared survey on an older save.
			if done.has("drink_water") and (done.has("survey_signal") or team_done.has("survey_signal")):
				for step: String in ["craft_builder", "build_fabricator"]:
					if not done.has(step):
						done.append(step)


func _known_ids(ids: Variant) -> Array:
	var out: Array = []
	if not ids is Array:
		return out
	for id: Variant in ids:
		if get_def(str(id)) != null and not out.has(str(id)):
			out.append(str(id))
	return out


static func _int_dict(d: Variant) -> Dictionary:
	var out: Dictionary = {}
	if d is Dictionary:
		for k: Variant in d:
			out[str(k)] = int(d[k])
	return out


# --- Hooks (forwarded by StoryService) -------------------------------------------------------------

func on_world_configured() -> void:
	if _connected:
		return
	_connected = true
	world.survival.stats_changed.connect(_on_stats_changed)
	world.unlocks.unlocks_changed.connect(_on_unlocks_changed)
	world.unlocks.scan_completed.connect(_on_scan_completed)
	world.inventory.items_received.connect(_on_items_received)
	world.inventory.inventory_changed.connect(_on_inventory_changed)
	world.inventory.item_consumed.connect(_on_item_consumed)
	world.crafting.craft_finished.connect(_on_craft_finished)
	world.building.piece_placed.connect(_on_piece_placed)
	world.story.log_collected.connect(_on_log_collected)


func on_peer_ready(info: PlayerInfo) -> void:
	_ensure(info.player_key)
	_advance(info.player_key, "", false)
	_send(info.player_key, "")


# --- Queries (server: any player; client: the local player) ----------------------------------------

func get_def(directive_id: String) -> DirectiveDef:
	for def: DirectiveDef in chain:
		if def.id == directive_id:
			return def
	return null


func is_done(player_key: String, directive_id: String) -> bool:
	if (records.get(player_key, {}).get("done", []) as Array).has(directive_id):
		return true
	var def := get_def(directive_id)
	return def != null and def.shared and team_done.has(directive_id)


## The step the player is on, or null when the chain is finished (or the record is not known yet).
func get_current(player_key: String) -> DirectiveDef:
	if not records.has(player_key):
		return null
	for def: DirectiveDef in chain:
		if not is_done(player_key, def.id):
			return def
	return null


## Index of the current step in `chain` (== chain.size() when finished, -1 when unknown).
func get_current_index(player_key: String) -> int:
	if not records.has(player_key):
		return -1
	var cur := get_current(player_key)
	return chain.find(cur) if cur != null else chain.size()


func has_record(player_key: String) -> bool:
	return records.has(player_key)


func is_chain_complete(player_key: String) -> bool:
	return records.has(player_key) and get_current(player_key) == null


## Progress of the current step as Vector2i(done units, goal units). Works on the owning client too
## (counts carried items from the inventory mirror).
func get_progress(player_key: String, def: DirectiveDef) -> Vector2i:
	if def == null:
		return Vector2i.ZERO
	if is_done(player_key, def.id):
		return Vector2i(def.goal(), def.goal())
	match def.kind:
		DirectiveDef.KIND_OBTAIN:
			var n := 0
			for item: Variant in def.items:
				n += mini(_item_units(player_key, def, str(item)), int(def.items[item]))
			return Vector2i(n, def.goal())
		DirectiveDef.KIND_SCAN:
			var c := world.unlocks.get_scan_count(player_key, def.target) if world.unlocks != null else 0
			return Vector2i(mini(c, def.goal()), def.goal())
	return Vector2i(0, def.goal())


## Per-item progress of an obtain step: max(carried, received while the step was active).
func get_item_progress(player_key: String, def: DirectiveDef, item_id: String) -> int:
	return mini(_item_units(player_key, def, item_id), int(def.items.get(item_id, 0)))


func _item_units(player_key: String, def: DirectiveDef, item_id: String) -> int:
	var received := 0
	if get_current(player_key) == def:
		received = int((records.get(player_key, {}).get("progress", {}) as Dictionary).get(item_id, 0))
	return maxi(_carried(player_key, item_id), received)


func _carried(player_key: String, item_id: String) -> int:
	if world == null or world.inventory == null:
		return 0
	var n := 0
	for inv_id: String in [InventoryService.player_inv_id(player_key), InventoryService.equip_inv_id(player_key)]:
		var inv := world.inventory.get_inventory(inv_id)
		if inv != null:
			n += inv.count_of(item_id)
	return n


# --- Server API -----------------------------------------------------------------------------------

## Server: complete a step for a player (events call this; tests and dev tools may too). Steps before
## it stay as they are. Returns false when unknown or already done.
func server_complete(player_key: String, directive_id: String) -> bool:
	var def := get_def(directive_id)
	if not is_server() or def == null or is_done(player_key, directive_id):
		return false
	var rec := _ensure(player_key)
	(rec["done"] as Array).append(directive_id)
	rec["progress"] = {}
	directive_completed.emit(player_key, directive_id)
	directives_changed.emit(player_key)
	if def.shared and not team_done.has(directive_id):
		team_done.append(directive_id)
		_share(player_key, directive_id)
	_advance(player_key, "", false)
	_send(player_key, directive_id)
	return true


func _ensure(player_key: String) -> Dictionary:
	if not records.has(player_key):
		records[player_key] = {"done": [], "progress": {}}
	return records[player_key]


## A shared step finished: every other online player counts it as done (and moves on if it was theirs).
## Offline players pick it up from `team_done` when they rejoin.
func _share(by_key: String, directive_id: String) -> void:
	if world.session == null:
		return
	var def := get_def(directive_id)
	for info: PlayerInfo in world.session.players.values():
		var key := info.player_key
		if key == by_key or not records.has(key):
			continue
		var was_current := _first_open_except(key, def) == def
		directives_changed.emit(key)
		if was_current:
			directive_completed.emit(key, directive_id)
		_advance(key, "", false)
		_send(key, directive_id if was_current else "")


## The player's first step not done, ignoring team credit for `shared_def` (its state before sharing).
func _first_open_except(player_key: String, shared_def: DirectiveDef) -> DirectiveDef:
	for def: DirectiveDef in chain:
		if def == shared_def:
			if not (records[player_key]["done"] as Array).has(def.id):
				return def
		elif not is_done(player_key, def.id):
			return def
	return null


## Completes the current step (and any following ones already satisfied) while they are met.
## `kind` + `fired`: an event of that kind satisfied the current step outright.
func _advance(player_key: String, kind: String, fired: bool) -> void:
	if not is_server() or not records.has(player_key):
		return
	var def := get_current(player_key)
	if def == null:
		return
	if (fired and def.kind == kind) or _is_met(player_key, def):
		server_complete(player_key, def.id)


## State check of a step (what an event-only kind cannot know returns false).
func _is_met(player_key: String, def: DirectiveDef) -> bool:
	match def.kind:
		DirectiveDef.KIND_LEAVE_AIR:
			var p := world.players.get_player_by_key(player_key) if world.players != null else null
			return p != null and world.survival != null and not world.survival.is_dead(player_key) \
				and not world.is_breathable(p.global_position)
		DirectiveDef.KIND_BLUEPRINT:
			return world.unlocks.is_blueprint_unlocked(player_key, def.target)
		DirectiveDef.KIND_SCAN:
			return world.unlocks.get_scan_count(player_key, def.target) >= def.count
		DirectiveDef.KIND_OBTAIN:
			for item: Variant in def.items:
				if _item_units(player_key, def, str(item)) < int(def.items[item]):
					return false
			return true
		DirectiveDef.KIND_CRAFT:
			var recipe := Content.get_recipe(def.target)
			if recipe == null:
				return false
			for item: Variant in recipe.outputs:
				if _carried(player_key, str(item)) > 0:
					return true
			return false
		DirectiveDef.KIND_BUILD:
			return world.building != null and not world.building.get_pieces_of(def.target).is_empty()
		DirectiveDef.KIND_LOG:
			return world.story.has_log(player_key, def.target)
	return false


# --- Events (server) --------------------------------------------------------------------------------

func _current_of_kind(player_key: String, kind: String) -> DirectiveDef:
	if not is_server():
		return null
	var def := get_current(player_key)
	return def if def != null and def.kind == kind else null


func _on_stats_changed(player_key: String, _stats: Dictionary) -> void:
	if _current_of_kind(player_key, DirectiveDef.KIND_LEAVE_AIR) != null:
		_advance(player_key, "", false)


func _on_unlocks_changed(player_key: String) -> void:
	if _current_of_kind(player_key, DirectiveDef.KIND_BLUEPRINT) != null:
		_advance(player_key, "", false)


func _on_scan_completed(player_key: String, _scannable_id: String, _unlocked: PackedStringArray) -> void:
	if _current_of_kind(player_key, DirectiveDef.KIND_SCAN) != null:
		_advance(player_key, "", false)


func _on_items_received(player_key: String, item_id: String, count: int) -> void:
	var def := _current_of_kind(player_key, DirectiveDef.KIND_OBTAIN)
	if def == null or not def.items.has(item_id):
		return
	var progress: Dictionary = records[player_key]["progress"]
	progress[item_id] = int(progress.get(item_id, 0)) + count
	_advance(player_key, "", false)
	if get_current(player_key) == def:
		directives_changed.emit(player_key)
		_send(player_key, "")


func _on_inventory_changed(inventory_id: String) -> void:
	if not is_server() or not inventory_id.begins_with("player:"):
		return
	var key := inventory_id.trim_prefix("player:")
	var def := get_current(key) if records.has(key) else null
	if def != null and def.kind in [DirectiveDef.KIND_OBTAIN, DirectiveDef.KIND_CRAFT]:
		_advance(key, "", false)


func _on_item_consumed(player_key: String, item_id: String) -> void:
	var def := _current_of_kind(player_key, DirectiveDef.KIND_CONSUME)
	if def == null or (def.target != "" and def.target != item_id):
		return
	var item := Content.get_item(item_id)
	if def.stat != "" and (item == null or float(item.consume_effects.get(def.stat, 0.0)) <= 0.0):
		return
	_advance(player_key, DirectiveDef.KIND_CONSUME, true)


func _on_piece_placed(_entity_id: int, piece_id: String) -> void:
	if not is_server():
		return
	for key: String in records.keys():
		var step := _current_of_kind(key, DirectiveDef.KIND_BUILD)
		if step != null and step.target == piece_id:
			_advance(key, "", false)


func _on_craft_finished(player_key: String, recipe_id: String) -> void:
	var def := _current_of_kind(player_key, DirectiveDef.KIND_CRAFT)
	if def != null and def.target == recipe_id:
		_advance(player_key, DirectiveDef.KIND_CRAFT, true)


func _on_log_collected(player_key: String, _log_id: String) -> void:
	if _current_of_kind(player_key, DirectiveDef.KIND_LOG) != null:
		_advance(player_key, "", false)


# --- Replication ----------------------------------------------------------------------------------

## Server: send a player their effective state. `completed` = a step just finished ("" = none).
func _send(player_key: String, completed: String) -> void:
	var peer := peer_for_key(player_key)
	if peer <= 0 or peer == multiplayer.get_unique_id() or not records.has(player_key):
		return
	var done := PackedStringArray()
	for def: DirectiveDef in chain:
		if is_done(player_key, def.id):
			done.append(def.id)
	_rpc_state.rpc_id(peer, player_key, done, (records[player_key]["progress"] as Dictionary).duplicate(), completed)


@rpc("authority", "call_remote", "reliable")
func _rpc_state(player_key: String, done: PackedStringArray, progress: Dictionary, completed: String) -> void:
	records[player_key] = {"done": Array(done), "progress": _int_dict(progress)}
	if completed != "":
		directive_completed.emit(player_key, completed)
	directives_changed.emit(player_key)
