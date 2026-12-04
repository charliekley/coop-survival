class_name UnlockService
extends WorldService
## Per-player blueprint unlocks and scan progress. Server-authoritative; each client mirrors its
## own record. OWNER: agent C (crafting/unlocks). The lead wrote a minimal working core.
##
## A blueprint unlocks recipes and/or build pieces (BlueprintDef). Recipes/pieces with an empty
## `requires_blueprint` are always available. Scanning a ScannableDef grants its blueprints once
## `scans_required` distinct instances have been scanned.

signal unlocks_changed(player_key: String)
## Fired on server and on the scanning client.
signal scan_completed(player_key: String, scannable_id: String, unlocked: PackedStringArray)
## LOCAL ONLY: the local scanner's progress on the aimed scannable (0..1); -1 when not scanning.
signal scan_progress(scannable_id: String, fraction: float)

## player_key -> {"blueprints": Array[String], "scanned": Array[String] (instance keys),
##                 "scan_counts": {scannable_id: int}}
var records: Dictionary = {}


func get_save_key() -> String:
	return "unlocks"


func serialize() -> Dictionary:
	return {"records": records}


func deserialize(data: Dictionary) -> void:
	records = data.get("records", {})


func on_peer_ready(info: PlayerInfo) -> void:
	_ensure(info.player_key)
	_push(info.player_key)


func _ensure(player_key: String) -> Dictionary:
	if not records.has(player_key):
		var defaults: Array = []
		for id: String in Content.blueprints:
			if (Content.blueprints[id] as BlueprintDef).default_unlocked:
				defaults.append(id)
		records[player_key] = {"blueprints": defaults, "scanned": [], "scan_counts": {}}
	return records[player_key]


# --- Queries --------------------------------------------------------------------------------------

func is_blueprint_unlocked(player_key: String, blueprint_id: String) -> bool:
	if blueprint_id == "":
		return true
	var bp := Content.get_blueprint(blueprint_id)
	if bp and bp.default_unlocked:
		return true
	var rec: Dictionary = records.get(player_key, {})
	return (rec.get("blueprints", []) as Array).has(blueprint_id)


func is_recipe_unlocked(player_key: String, recipe_id: String) -> bool:
	var r := Content.get_recipe(recipe_id)
	return r != null and is_blueprint_unlocked(player_key, r.requires_blueprint)


func is_build_piece_unlocked(player_key: String, piece_id: String) -> bool:
	var p := Content.get_build_piece(piece_id)
	return p != null and is_blueprint_unlocked(player_key, p.requires_blueprint)


func get_unlocked_blueprints(player_key: String) -> PackedStringArray:
	var rec: Dictionary = records.get(player_key, {})
	return PackedStringArray(rec.get("blueprints", []))


func has_scanned_instance(player_key: String, instance_key: String) -> bool:
	var rec: Dictionary = records.get(player_key, {})
	return (rec.get("scanned", []) as Array).has(instance_key)


func get_scan_count(player_key: String, scannable_id: String) -> int:
	var rec: Dictionary = records.get(player_key, {})
	return int((rec.get("scan_counts", {}) as Dictionary).get(scannable_id, 0))


# --- Server API -----------------------------------------------------------------------------------

func server_unlock(player_key: String, blueprint_id: String) -> bool:
	var rec := _ensure(player_key)
	var bps: Array = rec["blueprints"]
	if bps.has(blueprint_id) or not Content.has_blueprint(blueprint_id):
		return false
	bps.append(blueprint_id)
	_push(player_key)
	unlocks_changed.emit(player_key)
	return true


## Record a completed scan. Returns the blueprints newly unlocked (may be empty).
func server_register_scan(player_key: String, scannable_id: String, instance_key: String) -> PackedStringArray:
	var unlocked := PackedStringArray()
	var def := Content.get_scannable(scannable_id)
	if def == null:
		return unlocked
	var rec := _ensure(player_key)
	var scanned: Array = rec["scanned"]
	if scanned.has(instance_key):
		return unlocked
	scanned.append(instance_key)
	var counts: Dictionary = rec["scan_counts"]
	counts[scannable_id] = int(counts.get(scannable_id, 0)) + 1
	if int(counts[scannable_id]) >= def.scans_required:
		for bp: String in def.unlocks_blueprints:
			if server_unlock(player_key, bp):
				unlocked.append(bp)
		if def.grants_log != "":
			world.story.server_grant_log(player_key, def.grants_log)
	_push(player_key)
	scan_completed.emit(player_key, scannable_id, unlocked)
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_scan_completed.rpc_id(peer, player_key, scannable_id, unlocked)
	return unlocked


func _push(player_key: String) -> void:
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_record.rpc_id(peer, player_key, records.get(player_key, {}))


@rpc("authority", "call_remote", "reliable")
func _rpc_record(player_key: String, rec: Dictionary) -> void:
	records[player_key] = rec
	unlocks_changed.emit(player_key)


@rpc("authority", "call_remote", "reliable")
func _rpc_scan_completed(player_key: String, scannable_id: String, unlocked: PackedStringArray) -> void:
	scan_completed.emit(player_key, scannable_id, unlocked)


# --- Client requests -------------------------------------------------------------------------------

## The local scanner finished scanning an instance. TODO(agent C): validate distance on server.
func request_scan(scannable_id: String, instance_key: String) -> void:
	_srv_scan.rpc_id(1, scannable_id, instance_key)


@rpc("any_peer", "call_local", "reliable")
func _srv_scan(scannable_id: String, instance_key: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key != "":
		server_register_scan(key, scannable_id, instance_key)
