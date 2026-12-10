class_name StoryService
extends WorldService
## Data logs: placement at POIs (from DataLogDef.spawn_poi/spawn_offset) and per-player collection.
## OWNER: agent C.
##
## Log pickups are static and deterministic: every peer instances them locally on world configure
## for every DataLogDef with a spawn_poi. Interacting calls request_collect_log(log_id) and asks the
## local UI to open the reader (`world.request_ui("log", {"log_id": id})`). Collected logs are per
## player_key, saved, and mirrored to the owning client.

signal log_collected(player_key: String, log_id: String)

const PAD_SIZE := Vector3(0.5, 0.08, 0.35)
const PAD_COLOR := Color(0.18, 0.2, 0.22)
const SCREEN_COLOR := Color(0.3, 0.95, 0.85)
const PICKUP_INTERACT_DISTANCE := 3.0

var config: CraftingConfig = CraftingConfig.load_default()
## player_key -> Array[String] log ids in collection order (client: local player only).
var collected: Dictionary = {}
## log_id -> Vector3 world position of its pickup (every peer).
var pickup_positions: Dictionary = {}
var _root: Node3D


func get_save_key() -> String:
	return "story"


func serialize() -> Dictionary:
	return {"logs": collected.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	collected.clear()
	var saved: Dictionary = data.get("logs", {})
	for key: String in saved:
		var ids: Array = []
		for id: Variant in saved[key]:
			if Content.has_log(str(id)):
				ids.append(str(id))
		collected[key] = ids


func on_world_configured() -> void:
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


func on_peer_ready(info: PlayerInfo) -> void:
	var peer := peer_for_key(info.player_key)
	if peer > 0 and peer != multiplayer.get_unique_id():
		_rpc_snapshot.rpc_id(peer, info.player_key, get_collected_logs(info.player_key))


# --- Queries -------------------------------------------------------------------------------------

func has_log(player_key: String, log_id: String) -> bool:
	return (collected.get(player_key, []) as Array).has(log_id)


func get_collected_logs(player_key: String) -> PackedStringArray:
	return PackedStringArray(collected.get(player_key, []))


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
func _rpc_snapshot(player_key: String, ids: PackedStringArray) -> void:
	collected[player_key] = Array(ids)
