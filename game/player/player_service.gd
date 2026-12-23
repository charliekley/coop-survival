class_name PlayerService
extends WorldService
## Spawns/despawns player avatars and remembers each player's last position by player_key.
## OWNER: agent A (player). Contract documented in docs/ARCHITECTURE.md.

signal player_spawned(player: Player)
signal local_player_spawned(player: Player)
signal player_despawned(player_key: String)
## Every peer: a player marked a spot (T). One ping per player; a new one replaces the old.
signal pinged(player_key: String, pos: Vector3)
## Every peer: a player's suit accent colour (SuitPalette id) is known or changed.
signal suit_color_changed(player_key: String, color_id: String)

const PLAYER_SCENE := "res://game/player/player.tscn"
const PING_BEAM_HEIGHT := 6.0
const PING_BEAM_RADIUS := 0.06
const PING_HEAD_RADIUS := 0.25
const SUIT_COLOR_SETTING := "suit_color"

## Pings: how long they show, how far from the pinging player they may be, and the per-player rate limit.
@export var ping_lifetime_s: float = 30.0
@export var ping_max_distance: float = 400.0
@export var ping_min_interval_s: float = 0.5

## player_key -> {"pos": [x,y,z], "yaw": float, "name": String}
var records: Dictionary = {}
var container: Node3D
## player_key -> {"pos": Vector3, "until": float seconds (local clock)} on every peer.
var pings: Dictionary = {}
var _last_ping_s: Dictionary = {}
var _ping_markers: Dictionary = {}
## player_key -> SuitPalette id, on every peer. Not saved with the world: each player's choice lives in
## their own profile settings and is sent again on join.
var suit_colors: Dictionary = {}


func _ready() -> void:
	container = world.make_entity_container("Players", _spawn_player)
	local_player_spawned.connect(func(_p: Player) -> void: request_suit_color(local_suit_color_setting()))
	Settings.changed.connect(_on_setting_changed)


func get_save_key() -> String:
	return "players"


func serialize() -> Dictionary:
	for p: Player in get_all_players():
		_record(p)
	return {"records": records}


func deserialize(data: Dictionary) -> void:
	records = data.get("records", {})


func on_peer_ready(info: PlayerInfo) -> void:
	var rec: Dictionary = records.get(info.player_key, {})
	var pos := Codec.to_v3(rec.get("pos"), world.environment.get_spawn_point())
	var spawner: MultiplayerSpawner = container.get_meta("spawner")
	spawner.spawn({
		"peer_id": info.peer_id,
		"player_key": info.player_key,
		"name": info.display_name,
		"pos": Codec.v3(pos),
		"yaw": float(rec.get("yaw", 0.0)),
	})
	_rpc_suit_colors.rpc_id(info.peer_id, suit_colors)


func on_peer_left(info: PlayerInfo) -> void:
	var p := get_player_node(info.peer_id)
	if p:
		_record(p)
		p.queue_free()
	player_despawned.emit(info.player_key)


func _record(p: Player) -> void:
	records[p.player_key] = {"pos": Codec.v3(world.power.vehicles.safe_position(p) if world.power != null else p.global_position), "yaw": p.rotation.y, "name": p.display_name}


## Runs on every peer (MultiplayerSpawner spawn_function).
func _spawn_player(data: Dictionary) -> Node:
	var p: Player = (load(PLAYER_SCENE) as PackedScene).instantiate()
	p.name = str(int(data["peer_id"]))
	p.peer_id = int(data["peer_id"])
	p.player_key = str(data["player_key"])
	p.display_name = str(data["name"])
	p.position = Codec.to_v3(data["pos"])
	p.rotation.y = float(data.get("yaw", 0.0))
	p.set_multiplayer_authority(p.peer_id)
	p.ready.connect(func() -> void:
		player_spawned.emit(p)
		if p.is_local():
			local_player_spawned.emit(p), CONNECT_ONE_SHOT)
	return p


func get_player_node(peer_id: int) -> Player:
	return container.get_node_or_null(str(peer_id)) as Player if container else null


func get_player_by_key(player_key: String) -> Player:
	for p: Player in get_all_players():
		if p.player_key == player_key:
			return p
	return null


func get_local_player() -> Player:
	# The peer is gone for the last frames of a session that is shutting down.
	return get_player_node(multiplayer.get_unique_id()) if container and multiplayer.has_multiplayer_peer() else null


func get_all_players() -> Array[Player]:
	var out: Array[Player] = []
	if container:
		for c: Node in container.get_children():
			if c is Player and not c.is_queued_for_deletion():
				out.append(c)
	return out


# --- Suit colour ----------------------------------------------------------------------------------

## The suit colour id this PC's profile asks for (falls back to the default for bad values).
static func local_suit_color_setting() -> String:
	var id := str(Settings.get_value(SUIT_COLOR_SETTING, SuitPalette.DEFAULT_ID))
	return id if SuitPalette.is_valid(id) else SuitPalette.DEFAULT_ID


## A player's suit colour id (a stable per-key colour until their choice arrives).
func get_suit_color(player_key: String) -> String:
	return str(suit_colors.get(player_key, SuitPalette.id_for_key(player_key)))


## A player's suit colour (markers, pings and the avatar's accent bands).
func color_of(player_key: String) -> Color:
	return SuitPalette.color(get_suit_color(player_key))


func request_suit_color(color_id: String) -> void:
	if multiplayer.has_multiplayer_peer():
		_srv_suit_color.rpc_id(1, color_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_suit_color(color_id: String) -> void:
	if not is_server():
		return
	server_set_suit_color(sender_key(), color_id)


## Server: validate and broadcast a player's suit colour. Returns whether it was accepted.
func server_set_suit_color(player_key: String, color_id: String) -> bool:
	if player_key == "" or not SuitPalette.is_valid(color_id):
		return false
	_rpc_suit_color.rpc(player_key, color_id)
	return true


@rpc("authority", "call_local", "reliable")
func _rpc_suit_color(player_key: String, color_id: String) -> void:
	suit_colors[player_key] = color_id
	suit_color_changed.emit(player_key, color_id)


## Server -> a joining peer: everyone's colours so far.
@rpc("authority", "call_local", "reliable")
func _rpc_suit_colors(colors: Dictionary) -> void:
	for key: String in colors:
		if SuitPalette.is_valid(str(colors[key])):
			suit_colors[key] = str(colors[key])
			suit_color_changed.emit(key, str(colors[key]))


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == SUIT_COLOR_SETTING and get_local_player() != null:
		request_suit_color(local_suit_color_setting())


# --- Pings --------------------------------------------------------------------------------------

func request_ping(pos: Vector3) -> void:
	_srv_ping.rpc_id(1, pos)


@rpc("any_peer", "call_local", "reliable")
func _srv_ping(pos: Vector3) -> void:
	if not is_server():
		return
	server_ping(sender_key(), pos)


## Server: validate and broadcast a ping. Returns whether it was accepted.
func server_ping(player_key: String, pos: Vector3) -> bool:
	var p := get_player_by_key(player_key)
	if p == null or not pos.is_finite() or p.global_position.distance_to(pos) > ping_max_distance:
		return false
	if world.survival != null and world.survival.is_dead(player_key):
		return false
	var now := Time.get_ticks_msec() * 0.001
	if now - float(_last_ping_s.get(player_key, -INF)) < ping_min_interval_s:
		return false
	_last_ping_s[player_key] = now
	_rpc_ping.rpc(player_key, pos)
	return true


@rpc("authority", "call_local", "reliable")
func _rpc_ping(player_key: String, pos: Vector3) -> void:
	pings[player_key] = {"pos": pos, "until": Time.get_ticks_msec() * 0.001 + ping_lifetime_s}
	_show_ping_marker(player_key, pos)
	pinged.emit(player_key, pos)


## Live pings: [{"key", "pos"}] (expired ones are dropped).
func get_active_pings() -> Array[Dictionary]:
	var now := Time.get_ticks_msec() * 0.001
	var out: Array[Dictionary] = []
	for key: String in pings.keys():
		var pg: Dictionary = pings[key]
		if float(pg["until"]) < now:
			pings.erase(key)
			_clear_ping_marker(key)
		else:
			out.append({"key": key, "pos": pg["pos"]})
	return out


func _show_ping_marker(player_key: String, pos: Vector3) -> void:
	_clear_ping_marker(player_key)
	if DisplayServer.get_name() == "headless":
		return
	var color := color_of(player_key)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color, 0.6)
	mat.disable_fog = true
	var root := Node3D.new()
	root.name = "Ping_%s" % player_key.validate_node_name()
	var beam := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = PING_BEAM_RADIUS
	c.bottom_radius = PING_BEAM_RADIUS
	c.height = PING_BEAM_HEIGHT
	c.radial_segments = 6
	beam.mesh = c
	beam.material_override = mat
	beam.position.y = PING_BEAM_HEIGHT * 0.5
	root.add_child(beam)
	var head := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = PING_HEAD_RADIUS
	s.height = PING_HEAD_RADIUS * 2.0
	head.mesh = s
	head.material_override = mat
	head.position.y = PING_BEAM_HEIGHT
	root.add_child(head)
	for m: MeshInstance3D in [beam, head]:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(root)
	root.global_position = pos
	_ping_markers[player_key] = root
	# Held by id: a newer ping frees this marker before its timer ends.
	var marker_id := root.get_instance_id()
	get_tree().create_timer(ping_lifetime_s).timeout.connect(func() -> void:
		var current: Variant = _ping_markers.get(player_key)
		if is_instance_valid(current) and (current as Node).get_instance_id() == marker_id:
			_clear_ping_marker(player_key))


func _clear_ping_marker(player_key: String) -> void:
	var n: Variant = _ping_markers.get(player_key)
	if is_instance_valid(n):
		(n as Node).queue_free()
	_ping_markers.erase(player_key)


## Server: move a player (respawn, debug). Position authority is the owning peer, so ask it.
func server_teleport(player_key: String, pos: Vector3) -> void:
	if world.power != null:
		world.power.vehicles.server_unseat(player_key)
	var p := get_player_by_key(player_key)
	if p:
		p.teleport.rpc_id(p.peer_id, pos)
