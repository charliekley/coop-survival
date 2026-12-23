class_name UnlockService
extends WorldService
## Per-player blueprint unlocks and scan progress. Server-authoritative; each client mirrors its
## own record. OWNER: agent C (crafting/unlocks). The lead wrote a minimal working core.
##
## A blueprint unlocks recipes and/or build pieces (BlueprintDef). Recipes/pieces with an empty
## `requires_blueprint` are always available. Scanning a ScannableDef grants its blueprints once
## `scans_required` distinct instances have been scanned. `log_sequence` readouts are granted one per
## distinct instance scanned (1st instance -> 1st readout, ...).

signal unlocks_changed(player_key: String)
## Fired on server and on the scanning client.
signal scan_completed(player_key: String, scannable_id: String, unlocked: PackedStringArray)
## LOCAL ONLY: the local scanner's progress on the aimed scannable (0..1); -1 when not scanning.
signal scan_progress(scannable_id: String, fraction: float)

## player_key -> {"blueprints": Array[String], "scanned": Array[String] (instance keys),
##                 "scan_counts": {scannable_id: int}}
var records: Dictionary = {}
## instance_key -> {"id": scannable_id ("" = any), "pos": Vector3, "reach": float (m, 0 = config),
## "timed": bool}. Filled on every peer by whoever places scannable instances
## (`register_scannable_instance`); the server validates scans with it.
var scannable_instances: Dictionary = {}
## Server: player_key -> {"instance": instance_key, "msec": server ticks} of the scan the player's
## scanner says it started (`request_scan_begin`); timed instances need it. Not saved.
var _scan_starts: Dictionary = {}

var config: CraftingConfig = CraftingConfig.load_default()
var _props_root: Node3D


## Resource nodes are resolved from the live gathering registry.
const NODE_INSTANCE_PREFIX := "node_"
const WILD_PREFIX := "wild:"
const WILD_RANGE := 14.0
const SCANNER_TOOL_KIND := "scanner"
const MSEC_PER_S := 1000.0
## ItemDef.stats of side-grade scanners, read from the scanner in the player's hands: extra metres to
## wreckage and landmarks, extra metres to wildlife, extra scan time (fraction), aim cone (half angle in
## degrees), and 1 = a lost target restarts the scan at once.
const STAT_SCAN_REACH := "scan_reach"
const STAT_WILD_RANGE := "wild_range"
const STAT_SCAN_TIME := "scan_time"
const STAT_SCAN_CONE := "scan_cone"
const STAT_SCAN_STEADY := "scan_steady"


func on_world_configured() -> void:
	if _props_root == null:
		_props_root = ScanProps.build_all(world, self)
	world.players.local_player_spawned.connect(_on_local_player_spawned)


func _on_local_player_spawned(player: Player) -> void:
	var ctl := ScanController.new()
	ctl.name = "ScanController"
	player.add_child(ctl)
	ctl.setup(player, world)


## Everyone: tell the service where a scannable instance is (server uses it to validate scans).
## `reach` (m) overrides `config.scan_reach` for big things; `timed` makes the server check that the
## player's scanner reported the start of this scan at least ~scan_time ago (see check_scan).
func register_scannable_instance(instance_key: String, pos: Vector3, scannable_id: String = "",
		reach: float = 0.0, timed: bool = false) -> void:
	scannable_instances[instance_key] = {"id": scannable_id, "pos": pos, "reach": reach, "timed": timed}


func get_save_key() -> String:
	return "unlocks"


func serialize() -> Dictionary:
	return {"records": records}


func deserialize(data: Dictionary) -> void:
	records = data.get("records", {})


func on_peer_ready(info: PlayerInfo) -> void:
	_ensure(info.player_key)
	_push(info.player_key)


func on_peer_left(info: PlayerInfo) -> void:
	_scan_starts.erase(info.player_key)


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


## Research UI: {"unlocked": bool, "hint": String, "progress": [scanned, required],
## "sources": [{"scannable": id, "name": String, "scanned": int, "required": int}]}.
## `progress` is the source closest to completion (or [n, n] once unlocked, [0, 0] if nothing unlocks it).
func get_blueprint_status(player_key: String, blueprint_id: String) -> Dictionary:
	var bp := Content.get_blueprint(blueprint_id)
	var out := {"unlocked": is_blueprint_unlocked(player_key, blueprint_id),
		"hint": bp.hint if bp else "", "progress": [0, 0], "sources": []}
	var best := -1.0
	for sid: String in Content.scannables:
		var def: ScannableDef = Content.scannables[sid]
		if not def.unlocks_blueprints.has(blueprint_id):
			continue
		var scanned := mini(get_scan_count(player_key, sid), def.scans_required)
		(out["sources"] as Array).append({"scannable": sid, "name": def.display_name,
			"scanned": scanned, "required": def.scans_required})
		var frac := float(scanned) / float(maxi(1, def.scans_required))
		if frac > best:
			best = frac
			out["progress"] = [scanned, def.scans_required]
	if out["unlocked"] and best >= 0.0:
		var req: int = (out["progress"] as Array)[1]
		out["progress"] = [req, req]
	return out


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
	if scannable_id.begins_with("bio_"):
		instance_key = scannable_id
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
	var nth := int(counts[scannable_id]) - 1
	if nth < def.log_sequence.size():
		world.story.server_grant_log(player_key, def.log_sequence[nth])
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

## The local scanner finished scanning an instance (see ScanController).
func request_scan(scannable_id: String, instance_key: String) -> void:
	_srv_scan.rpc_id(1, scannable_id, instance_key)


## The local scanner started (or restarted) scanning an instance. Timed instances need this first.
func request_scan_begin(scannable_id: String, instance_key: String) -> void:
	_srv_scan_begin.rpc_id(1, scannable_id, instance_key)


## What a finished scan is remembered under: the species for wildlife, else the instance.
static func record_key(scannable_id: String, instance_key: String) -> String:
	return scannable_id if scannable_id.begins_with("bio_") else instance_key


## The live body determines identity and reach. Only the species goes in the save.
func _scan_target(instance_key: String) -> Dictionary:
	if instance_key.begins_with(NODE_INSTANCE_PREFIX) and not scannable_instances.has(instance_key):
		return _node_target(instance_key)
	if not instance_key.begins_with(WILD_PREFIX):
		return scannable_instances.get(instance_key,{})
	if instance_key == HorizonGiant.INSTANCE_KEY:
		return world.creatures.giant.scan_target() if world.creatures != null else {}
	var id := instance_key.trim_prefix(WILD_PREFIX).to_int()
	if id<=0 or instance_key!=WILD_PREFIX+str(id) or world.creatures==null:
		return {}
	var animal := world.creatures.get_creature(id)
	if animal==null or not animal.is_alive():
		return {}
	var span := maxf(animal.p("collider_w",1.0), animal.p("collider_d",1.0))
	return {"id":"bio_"+animal.def.id, "pos":animal.global_position, "timed":true,
		"reach":WILD_RANGE+1.5+span*.5}


## A scannable resource node, while it stands ({} otherwise).
func _node_target(instance_key: String) -> Dictionary:
	if world.gathering == null:
		return {}
	var id := instance_key.trim_prefix(NODE_INSTANCE_PREFIX).to_int()
	if instance_key != NODE_INSTANCE_PREFIX + str(id) or not world.gathering.is_node_alive(id):
		return {}
	var def := world.gathering.get_node_def(id)
	if def == null or def.scannable_id == "":
		return {}
	return {"id": def.scannable_id, "pos": world.gathering.get_node_position(id)}


@rpc("any_peer", "call_local", "reliable")
func _srv_scan_begin(scannable_id: String, instance_key: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	var inst := _scan_target(instance_key)
	if key == "" or inst.is_empty() or not str(inst["id"]) in ["", scannable_id]:
		return
	if instance_key.begins_with(WILD_PREFIX):
		var observer := world.players.get_player_by_key(key)
		if observer == null or not has_scanner(key) \
				or observer.global_position.distance_to(inst.pos) > float(inst.reach) + _scanner_stat(key, STAT_WILD_RANGE):
			return
	_scan_starts[key] = {"instance": instance_key, "msec": Time.get_ticks_msec()}


func scan_seconds(key: String, def: ScannableDef) -> float:
	var reduction := world.inventory.get_equipment_stat(key,"scan_reduction")
	return def.scan_time * (1.0 - clampf(reduction,0.0,0.5)) * maxf(0.1, 1.0 + _scanner_stat(key, STAT_SCAN_TIME))


## Server: does the player carry a scanner (any item with tool_kind "scanner") in their backpack?
func has_scanner(player_key: String) -> bool:
	return get_scanner(player_key) != null


## The scanner a player is using: the one in their hands if they really carry it, else the first in their
## backpack (null = none). On a client only the local player's inventory is known.
func get_scanner(player_key: String) -> ItemDef:
	var inv := world.inventory.get_player_inventory(player_key) if world.inventory != null else null
	if inv == null:
		return null
	var player := world.players.get_player_by_key(player_key) if world.players != null else null
	var held := Content.get_item(player.held_item_id) if player != null and Content.has_item(player.held_item_id) else null
	if held != null and held.tool_kind == SCANNER_TOOL_KIND and inv.count_of(held.id) > 0:
		return held
	for s: Dictionary in inv.slots:
		var def := Content.get_item(str(s["id"])) if not s.is_empty() else null
		if def != null and def.tool_kind == SCANNER_TOOL_KIND:
			return def
	return null


func _scanner_stat(player_key: String, stat: String) -> float:
	var def := get_scanner(player_key)
	return def.get_stat(stat) if def != null else 0.0


## Server: "" if `player_key` may register a scan of this instance now, else a reason.
func check_scan(player_key: String, scannable_id: String, instance_key: String) -> String:
	if Content.get_scannable(scannable_id) == null:
		return "unknown scannable"
	if instance_key == "":
		return "no instance"
	if scannable_id.begins_with("bio_") and (not instance_key.begins_with(WILD_PREFIX) or get_scan_count(player_key,scannable_id)>0):
		return "invalid observation"
	var inst := _scan_target(instance_key)
	if inst.is_empty():
		return "unknown instance"
	if world.survival != null and world.survival.is_dead(player_key):
		return "incapacitated"
	var inst_id := str(inst["id"])
	if inst_id != "" and inst_id != scannable_id:
		return "instance mismatch"
	var player := world.players.get_player_by_key(player_key)
	var reach := float(inst.get("reach", 0.0))
	if reach <= 0.0:
		reach = config.scan_reach
	if player == null:
		return "too far"
	var distance := player.global_position.distance_to(inst["pos"])
	var extra := _scanner_stat(player_key, STAT_WILD_RANGE if instance_key.begins_with(WILD_PREFIX) else STAT_SCAN_REACH)
	if distance > reach + extra:
		return "too far"
	if not has_scanner(player_key):
		return "no scanner"
	# Reading from beyond arm's length has to take the time the scanner says it takes.
	if bool(inst.get("timed", false)) or distance > reach:
		var start: Dictionary = _scan_starts.get(player_key, {})
		if str(start.get("instance", "")) != instance_key:
			return "scan not started"
		var elapsed := float(Time.get_ticks_msec() - int(start["msec"])) / MSEC_PER_S
		if elapsed < scan_seconds(player_key, Content.get_scannable(scannable_id)) * config.scan_time_tolerance:
			return "too fast"
	return ""


@rpc("any_peer", "call_local", "reliable")
func _srv_scan(scannable_id: String, instance_key: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key != "" and check_scan(key, scannable_id, instance_key) == "":
		_scan_starts.erase(key)
		server_register_scan(key, scannable_id, instance_key)
