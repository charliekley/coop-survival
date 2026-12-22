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
## under "directives". `wreck` (WreckService, node "Wreck") works the same way for the wreck interior, and
## `aftermath` (AftermathService, node "Aftermath") for what the chosen ending leaves in the world, and
## `changes` (WorldChanges, node "Changes") for how discoveries change places and animals, and
## `traces` (SideStories, node "Traces") for the optional stories.

signal log_collected(player_key: String, log_id: String)
## A player's read markers changed (server and that player's client).
signal logs_read_changed(player_key: String)

## DataLogDef.arc of the landmark scanner readouts.
const SURVEY_ARC := "survey"
## Tender relic readouts (ScannableDef "tender_relic".log_sequence), also listed under Discoveries.
const RELIC_ARC := "relic"
## Readouts of the wreck interior (WreckInterior.SCANS), also listed under Discoveries.
const WRECK_ARC := "wreck"
## Arcs the PDA Discoveries tab lists, in display order.
const DISCOVERY_ARCS: PackedStringArray = [SURVEY_ARC, RELIC_ARC, WRECK_ARC]

const PAD_SIZE := Vector3(0.5, 0.08, 0.35)
const PAD_COLOR := Color(0.18, 0.2, 0.22)
const SCREEN_COLOR := Color(0.3, 0.95, 0.85)
const PICKUP_INTERACT_DISTANCE := 3.0
const SAVE_DIRECTIVES := "directives"
const SAVE_WRECK := "wreck"
const SAVE_AFTERMATH := "aftermath"
const SAVE_CHANGES := "changes"
const SAVE_TRACES := "traces"
const ANSWER := "log_signal_answer"
const LIFT := "log_lift"
const GARDEN := "log_garden"
const RETURN := "log_return"
const ROUTES := [LIFT, GARDEN, RETURN]
const EVIDENCE := {
	"log_aft_hydroponics": "Aft condensers",
	"survey_ruin_ring": "Stone ring",
	"log_trail_cave": "Cave recorder",
}
## Derived from collected records. A solo session has exactly the same authority as a host.
const CHART_SIZE := 128
const CHART_RADIUS := 9
const CHART_PERIOD := 0.35
var _charts: Dictionary = {}
var _last_cell: Dictionary = {}
var _survey_time := 0.0
var chart_revision := 0
var route := ""
signal evidence_changed
## Server and clients: `wildlife()` reads differently now.
signal wildlife_changed

var config: CraftingConfig = CraftingConfig.load_default()
## player_key -> Array[String] log ids in collection order (client: local player only).
var collected: Dictionary = {}
## Derived from the existing per-player survey logs, including old saves.
var _surveys: Dictionary[String, int] = {}
## player_key -> Array[String] collected log ids the player has opened (client: local player only).
var read: Dictionary = {}
## log_id -> Vector3 world position of its pickup (every peer).
var pickup_positions: Dictionary = {}
## The pod computer's directive chain (per-player guidance steps). Same node path on every peer.
var directives: DirectiveService
## The wreck interior's hatch, cell and lockers. Same node path on every peer.
var wreck: WreckService
## What the chosen ending leaves in the world. Same node path on every peer.
var aftermath: AftermathService
## How the world answers to discoveries. Same node path on every peer.
var changes: WorldChanges
## The optional side stories. Same node path on every peer.
var traces: SideStories
var _wildlife: Dictionary = {}
var _root: Node3D


func _ready() -> void:
	directives = DirectiveService.new()
	directives.name = "Directives"
	directives.world = world
	add_child(directives)
	wreck = WreckService.new()
	wreck.name = "Wreck"
	wreck.world = world
	add_child(wreck)
	aftermath = AftermathService.new()
	aftermath.name = "Aftermath"
	aftermath.world = world
	add_child(aftermath)
	changes = WorldChanges.new()
	changes.name = "Changes"
	changes.world = world
	add_child(changes)
	traces = SideStories.new()
	traces.name = "Traces"
	traces.world = world
	add_child(traces)


func get_save_key() -> String:
	return "story"


func serialize() -> Dictionary:
	var charts := {}
	for key: String in _charts:
		charts[key] = Marshalls.raw_to_base64(_charts[key])
	return {"charts": charts, "logs": collected.duplicate(true), "read": read.duplicate(true), SAVE_DIRECTIVES: directives.serialize(),
		SAVE_WRECK: wreck.serialize(), SAVE_AFTERMATH: aftermath.serialize(),
		SAVE_CHANGES: changes.serialize(), SAVE_TRACES: traces.serialize()}


## Saves from before read markers have no "read": everything collected then counts as read.
func deserialize(data: Dictionary) -> void:
	_charts.clear()
	_last_cell.clear()
	var charts: Dictionary = data.get("charts", {})
	for key: String in charts:
		var cells := Marshalls.base64_to_raw(str(charts[key]))
		if cells.size() == CHART_SIZE * CHART_SIZE:
			_charts[key] = cells
	chart_revision += 1
	collected.clear()
	_surveys.clear()
	read.clear()
	var saved: Dictionary = data.get("logs", {})
	for key: String in saved:
		collected[key] = _known_logs(saved[key])
	var saved_read: Dictionary = data.get("read", collected)
	for key: String in saved_read:
		read[key] = _known_logs(saved_read[key])
	route = ""
	for id: String in ROUTES:
		if crew_found(id):
			route = id
			break
	directives.deserialize(data.get(SAVE_DIRECTIVES, {}))
	wreck.deserialize(data.get(SAVE_WRECK, {}))
	aftermath.deserialize(data.get(SAVE_AFTERMATH, {}))
	changes.deserialize(data.get(SAVE_CHANGES, {}))
	traces.deserialize(data.get(SAVE_TRACES, {}))


static func _known_logs(ids: Variant) -> Array:
	var out: Array = []
	for id: Variant in ids:
		if Content.has_log(str(id)) and not out.has(str(id)):
			out.append(str(id))
	return out


func on_world_configured() -> void:
	directives.on_world_configured()
	wreck.on_world_configured()
	aftermath.on_world_configured()
	changes.on_world_configured()
	traces.on_world_configured()
	if _root != null:
		return
	if is_server():
		world.crafting.craft_finished.connect(_listen_for_scanner)
		world.building.piece_placed.connect(_listen_for_base)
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
	if is_server() and route != "":
		var known: Array = collected.get(info.player_key, [])
		for id: String in [ANSWER, route]:
			if not known.has(id):
				known.append(id)
		collected[info.player_key] = known
	var peer := peer_for_key(info.player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_snapshot.rpc_id(peer, info.player_key, get_collected_logs(info.player_key),
			PackedStringArray(read.get(info.player_key, [])), chart(info.player_key))
	directives.on_peer_ready(info)
	wreck.on_peer_ready(info)
	aftermath.on_peer_ready(info)
	changes.on_peer_ready(info)
	traces.on_peer_ready(info)


# --- The changed world ----------------------------------------------------------------------------

## Ground the story took (x, z, radius): nothing may be built there and no other story site goes there.
func story_circles() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for id: String in aftermath.sites:
		var at := aftermath.sites[id].origin
		out.append(Vector3(at.x, at.z, float(AftermathService.SITES[id][1])))
	out.append_array(changes.circles())
	out.append_array(traces.circles())
	return out


## [label, position] of the places the map shows because of the story.
func get_markers() -> Array[Array]:
	return aftermath.get_markers()


## How discoveries and endings changed the animals (all keys optional): "grazers" extra lantern grazers alive
## at once, "grazer_share" factor on their number, "young" false = no juveniles, "grove" they also live in the
## grove, "flee" factor on how close people get, "stalkers" extra stalkers, "dark" herds hide their lures. CreatureService applies it.
func wildlife() -> Dictionary:
	return _wildlife


func refresh_wildlife() -> void:
	var now := aftermath.wildlife().duplicate()
	var other := changes.wildlife()
	for key: String in other:
		now[key] = float(now[key]) * float(other[key]) if key == "flee" and now.has(key) else other[key]
	if now == _wildlife:
		return
	_wildlife = now
	wildlife_changed.emit()


# --- Queries -------------------------------------------------------------------------------------

func _listen_for_scanner(key: String, recipe: String) -> void:
	if recipe == "scanner":
		server_grant_log(key, "log_first_call")


func _listen_for_base(id: int, piece: String) -> void:
	if piece == "fabricator":
		var key := world.building.get_piece_owner(id)
		if key != "":
			server_grant_log(key, "log_room_tone")


## A single survivor can find all three records. On shared worlds anyone can supply a clue.
func crew_found(log_id: String) -> bool:
	for key: String in collected:
		if has_log(key, log_id):
			return true
	return false


func found_count() -> int:
	var count := 0
	for clue: String in EVIDENCE:
		if crew_found(clue):
			count += 1
	return count


## Only the local authority can commit the shared decision. No remote endpoint.
func choose_route(id: String) -> bool:
	if not is_server() or route != "" or not ROUTES.has(id) or not has_log(world.local_player_key(), ANSWER):
		return false
	if id == RETURN and found_count() < EVIDENCE.size():
		return false
	route = id
	for info: PlayerInfo in world.session.players.values():
		server_grant_log(info.player_key, id)
	return true


func survey_count(player_key: String) -> int:
	if not _surveys.has(player_key):
		_surveys[player_key] = get_collected_in_arc(player_key, SURVEY_ARC).size()
	return _surveys[player_key]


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
	_surveys.erase(player_key)
	if ROUTES.has(log_id):
		route = log_id
	if EVIDENCE.has(log_id):
		evidence_changed.emit()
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
	_surveys.erase(player_key)
	if ROUTES.has(log_id):
		route = log_id
	if EVIDENCE.has(log_id):
		evidence_changed.emit()
	log_collected.emit(player_key, log_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(player_key: String, ids: PackedStringArray, read_ids: PackedStringArray, cells: PackedByteArray) -> void:
	_charts[player_key] = cells
	chart_revision += 1
	collected[player_key] = Array(ids)
	route = ""
	for id: String in ROUTES:
		if ids.has(id):
			route = id
			break
	_surveys.erase(player_key)
	read[player_key] = Array(read_ids)
	logs_read_changed.emit(player_key)


func map_online(key: String) -> bool:
	return world.unlocks != null and world.unlocks.is_blueprint_unlocked(key, "bp_fabricator")


func compass_online(key: String) -> bool:
	return has_log(key, "log_first_call") or map_online(key) or directives.is_done(key, "craft_scanner")


func chart(key: String) -> PackedByteArray:
	if not _charts.has(key):
		var cells := PackedByteArray()
		cells.resize(CHART_SIZE * CHART_SIZE)
		_charts[key] = cells
	return _charts[key]


func chart_cell(pos: Vector3) -> Vector2i:
	var uv := Vector2(pos.x, pos.z) / world.environment.get_world_size() + Vector2.ONE * 0.5
	return Vector2i((uv * CHART_SIZE).floor()).clampi(0, CHART_SIZE - 1)


func explored(key: String, pos: Vector3) -> bool:
	var cell := chart_cell(pos)
	return chart(key)[cell.y * CHART_SIZE + cell.x] > 0


## Record walks from spawn, even before the wreck restores the display.
func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured() or not is_server():
		return
	_survey_time += delta
	if _survey_time < CHART_PERIOD:
		return
	_survey_time = 0.0
	for p: Player in world.players.get_all_players():
		survey_position(p.player_key, p.global_position)


func survey_position(key: String, pos: Vector3) -> void:
	if not is_server() or not pos.is_finite():
		return
	var cell := chart_cell(pos)
	if _last_cell.get(key, Vector2i(-1,-1)) == cell:
		return
	_last_cell[key] = cell
	server_chart(key, pos)


## Host: uncovers the map around `pos` for one player, whether or not they have been there.
func server_chart(key: String, pos: Vector3) -> void:
	var cell := chart_cell(pos)
	if _stamp(key, cell):
		var peer := peer_for_key(key)
		if peer > 1:
			_rpc_survey.rpc_id(peer, key, cell)


@rpc("authority", "call_remote", "reliable")
func _rpc_survey(key: String, cell: Vector2i) -> void:
	_stamp(key, cell)


func _stamp(key: String, cell: Vector2i) -> bool:
	var cells := chart(key)
	var changed := false
	for y in range(maxi(0, cell.y - CHART_RADIUS), mini(CHART_SIZE, cell.y + CHART_RADIUS + 1)):
		for x in range(maxi(0, cell.x - CHART_RADIUS), mini(CHART_SIZE, cell.x + CHART_RADIUS + 1)):
			var i := y * CHART_SIZE + x
			if cells[i] == 0 and cell.distance_squared_to(Vector2i(x, y)) <= CHART_RADIUS * CHART_RADIUS:
				cells[i] = 255
				changed = true
	if changed:
		chart_revision += 1
	return changed
