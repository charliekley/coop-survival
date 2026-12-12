class_name StoryService
extends WorldService
## Data logs: placement at POIs (from DataLogDef.spawn_poi/spawn_offset) and per-player collection.
## OWNER: agent C.
##
## Log pickups are static and deterministic: every peer instances them locally on world configure
## for every DataLogDef with a spawn_poi. Interacting calls request_collect_log(log_id) and asks the
## local UI to open the reader (`world.request_ui("log", {"log_id": id})`). Collected logs are per
## player_key, saved, and mirrored to the owning client, together with which of them the player has
## read (the PDA's unread markers).
##
## Survey entries (arc SURVEY_ARC) are scanner readouts granted by scanning a landmark
## (ScannableDef "landmark_<id>".grants_log); the PDA lists them under Discoveries, with the Tender
## relic readouts (arc RELIC_ARC).
##
## The escape pod's directive chain (the "first 15 minutes" guidance) is `directives`, a
## DirectiveService child node ("Directives") this service creates, forwards its hooks to and saves
## under "directives".

signal log_collected(player_key: String, log_id: String)
## A player's read markers changed (server and that player's client).
signal logs_read_changed(player_key: String)

## DataLogDef.arc of the landmark scanner readouts.
const SURVEY_ARC := "survey"
## Tender relic readouts (ScannableDef "tender_relic".log_sequence), also listed under Discoveries.
const RELIC_ARC := "relic"
## Arcs the PDA Discoveries tab lists, in display order.
const DISCOVERY_ARCS: PackedStringArray = [SURVEY_ARC, RELIC_ARC]

const PAD_SIZE := Vector3(0.5, 0.08, 0.35)
const PAD_COLOR := Color(0.18, 0.2, 0.22)
const SCREEN_COLOR := Color(0.3, 0.95, 0.85)
const PICKUP_INTERACT_DISTANCE := 3.0
const SAVE_DIRECTIVES := "directives"

var config: CraftingConfig = CraftingConfig.load_default()
## player_key -> Array[String] log ids in collection order (client: local player only).
var collected: Dictionary = {}
## player_key -> Array[String] collected log ids the player has opened (client: local player only).
var read: Dictionary = {}
## log_id -> Vector3 world position of its pickup (every peer).
var pickup_positions: Dictionary = {}
## The pod computer's directive chain (per-player guidance steps). Same node path on every peer.
var directives: DirectiveService
var _root: Node3D


func _ready() -> void:
	directives = DirectiveService.new()
	directives.name = "Directives"
	directives.world = world
	add_child(directives)


func get_save_key() -> String:
	return "story"


func serialize() -> Dictionary:
	return {"logs": collected.duplicate(true), "read": read.duplicate(true), SAVE_DIRECTIVES: directives.serialize()}


## Saves from before read markers have no "read": everything collected then counts as read.
func deserialize(data: Dictionary) -> void:
	collected.clear()
	read.clear()
	var saved: Dictionary = data.get("logs", {})
	for key: String in saved:
		collected[key] = _known_logs(saved[key])
	var saved_read: Dictionary = data.get("read", collected)
	for key: String in saved_read:
		read[key] = _known_logs(saved_read[key])
	directives.deserialize(data.get(SAVE_DIRECTIVES, {}))


static func _known_logs(ids: Variant) -> Array:
	var out: Array = []
	for id: Variant in ids:
		if Content.has_log(str(id)) and not out.has(str(id)):
			out.append(str(id))
	return out


func on_world_configured() -> void:
	directives.on_world_configured()
	if _root != null:
		return
	_root = Node3D.new()
	_root.name = "LogPickups"
	world.add_child(_root)
	var ids: Array = Content.logs.keys()
	ids.sort()
	for id: String in ids:
		var def: DataLogDef = Content.logs[id]
		if def.spawn_poi == "":
			continue
		var poi := world.environment.get_poi(def.spawn_poi)
		var pos := Vector3(poi.x + def.spawn_offset.x, 0.0, poi.z + def.spawn_offset.z)
		pos.y = world.get_height(pos.x, pos.z)
		pickup_positions[id] = pos
		_root.add_child(_build_pickup(def, pos))
	DetailCulling.follow_preset(world, [_root])


func on_peer_ready(info: PlayerInfo) -> void:
	var peer := peer_for_key(info.player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_snapshot.rpc_id(peer, info.player_key, get_collected_logs(info.player_key),
			PackedStringArray(read.get(info.player_key, [])))
	directives.on_peer_ready(info)


# --- Queries -------------------------------------------------------------------------------------

func has_log(player_key: String, log_id: String) -> bool:
	return (collected.get(player_key, []) as Array).has(log_id)


func get_collected_logs(player_key: String) -> PackedStringArray:
	return PackedStringArray(collected.get(player_key, []))


## Collected logs of one arc ("" = all), in DataLogDef.order.
func get_collected_in_arc(player_key: String, arc: String) -> Array[DataLogDef]:
	var out: Array[DataLogDef] = []
	for id: String in get_collected_logs(player_key):
		var def := Content.get_log(id)
		if def != null and (arc == "" or def.arc == arc):
			out.append(def)
	out.sort_custom(func(a: DataLogDef, b: DataLogDef) -> bool: return a.order < b.order)
	return out


## Every log of an arc in the game (collected or not), e.g. to show "2 of 6 sites surveyed".
static func count_in_arc(arc: String) -> int:
	var n := 0
	for id: String in Content.logs:
		if (Content.logs[id] as DataLogDef).arc == arc:
			n += 1
	return n


func is_log_read(player_key: String, log_id: String) -> bool:
	return (read.get(player_key, []) as Array).has(log_id)


## Collected but not yet opened logs of one arc ("" = all).
func get_unread_logs(player_key: String, arc: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for def: DataLogDef in get_collected_in_arc(player_key, arc):
		if not is_log_read(player_key, def.id):
			out.append(def.id)
	return out


# --- Pickups -------------------------------------------------------------------------------------

func _build_pickup(def: DataLogDef, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Log_" + def.id
	body.position = pos + Vector3(0, PAD_SIZE.y * 0.5, 0)
	body.collision_layer = ScanProps.LAYER_STRUCTURE | ScanProps.LAYER_INTERACTABLE
	body.collision_mask = 0
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = PAD_SIZE
	base.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = PAD_COLOR
	base.material_override = mat
	body.add_child(base)
	var screen := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(PAD_SIZE.x * 0.8, PAD_SIZE.y * 0.3, PAD_SIZE.z * 0.75)
	screen.mesh = sm
	var smat := StandardMaterial3D.new()
	smat.albedo_color = SCREEN_COLOR
	smat.emission_enabled = true
	smat.emission = SCREEN_COLOR
	smat.emission_energy_multiplier = 2.5
	screen.material_override = smat
	screen.position.y = PAD_SIZE.y * 0.5
	body.add_child(screen)
	var light := OmniLight3D.new()
	light.light_color = SCREEN_COLOR
	light.light_energy = 0.4
	light.omni_range = 2.5
	light.position.y = 0.3
	body.add_child(light)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PAD_SIZE
	shape.shape = box
	body.add_child(shape)
	var inter := Interactable.new()
	inter.name = "Interactable"
	inter.prompt = "Read %s" % def.display_name
	inter.max_distance = PICKUP_INTERACT_DISTANCE
	inter.target_id = def.id
	body.add_child(inter)
	inter.interacted.connect(func(_p: Player) -> void: _on_pickup_used(def.id))
	return body


func _on_pickup_used(log_id: String) -> void:
	request_collect_log(log_id)
	world.request_ui("log", {"log_id": log_id})


# --- Client requests / server API ----------------------------------------------------------------

## The local player opened a log in the PDA or the log reader (clears its unread marker).
func request_mark_read(log_id: String) -> void:
	_srv_mark_read.rpc_id(1, log_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_mark_read(log_id: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or not has_log(key, log_id) or is_log_read(key, log_id):
		return
	var ids: Array = read.get(key, [])
	ids.append(log_id)
	read[key] = ids
	logs_read_changed.emit(key)
	var peer := peer_for_key(key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_read.rpc_id(peer, key, PackedStringArray(ids))


@rpc("authority", "call_remote", "reliable")
func _rpc_read(player_key: String, ids: PackedStringArray) -> void:
	read[player_key] = Array(ids)
	logs_read_changed.emit(player_key)

func request_collect_log(log_id: String) -> void:
	_srv_collect.rpc_id(1, log_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_collect(log_id: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "" or not pickup_positions.has(log_id):
		return
	var player := world.players.get_player_by_key(key)
	if player == null or player.global_position.distance_to(pickup_positions[log_id]) > config.log_reach:
		return
	server_grant_log(key, log_id)


## Server: give a player a log (idempotent). Used by pickups and by scans (`grants_log`).
func server_grant_log(player_key: String, log_id: String) -> void:
	if not is_server() or not Content.has_log(log_id) or has_log(player_key, log_id):
		return
	var ids: Array = collected.get(player_key, [])
	ids.append(log_id)
	collected[player_key] = ids
	log_collected.emit(player_key, log_id)
	var peer := peer_for_key(player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_logged.rpc_id(peer, player_key, log_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_logged(player_key: String, log_id: String) -> void:
	var ids: Array = collected.get(player_key, [])
	if not ids.has(log_id):
		ids.append(log_id)
		collected[player_key] = ids
	log_collected.emit(player_key, log_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(player_key: String, ids: PackedStringArray, read_ids: PackedStringArray) -> void:
	collected[player_key] = Array(ids)
	read[player_key] = Array(read_ids)
	logs_read_changed.emit(player_key)
