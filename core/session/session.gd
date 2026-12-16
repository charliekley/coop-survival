class_name Session
extends Node
## One running game instance: owns its own SceneMultiplayer, the transport, the player registry
## and the World. Nothing session-related lives in autoloads, so tests can run a host Session and
## several client Sessions side by side in ONE process (each with its own multiplayer branch).
##
## Usage:
##   var s := Session.new()
##   add_child(s)
##   s.start_host(TransportFactory.create("enet"), {"world_name": "test", "new": true}, identity)
##   s.start_client(TransportFactory.create("enet"), "127.0.0.1:24565", identity)
## `identity` = {"player_key": String, "display_name": String}.

enum Mode { NONE, SOLO, HOST, CLIENT }

signal connected                         ## client: welcomed by host, world configured
signal connection_failed(reason: String) ## client: could not connect / rejected
signal disconnected(reason: String)      ## client: lost the host
signal player_joined(info: PlayerInfo)   ## everyone
signal player_left(info: PlayerInfo)     ## everyone
signal world_created(world: World)       ## the World node was added (not yet configured on clients)

const WORLD_SCENE := "res://core/world/world.tscn"

var mode: Mode = Mode.NONE
var transport: Transport
var scene_multiplayer: SceneMultiplayer
var world: World
## peer_id -> PlayerInfo for every registered player (mirrored on clients).
var players: Dictionary = {}
var local_identity: Dictionary = {}
## Where saves go. Tests override this to keep user saves untouched.
var save_root: String = "user://saves"
## Set false in tests/bots to avoid creating the local player's camera/UI.
var headless_local_player: bool = false
## Tests set this false so worlds skip terrain meshes, flora and ambience (collision is still built).
## Keeps in-editor test runs (which have a window) as fast as headless ones.
var visuals_enabled: bool = true

var _connect_deadline_ms: int = 0
var _closing: bool = false


func _enter_tree() -> void:
	add_to_group(GameConstants.SESSION_GROUP)
	scene_multiplayer = SceneMultiplayer.new()
	get_tree().set_multiplayer(scene_multiplayer, get_path())
	scene_multiplayer.peer_connected.connect(_on_peer_connected)
	scene_multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	scene_multiplayer.connected_to_server.connect(_on_connected_to_server)
	scene_multiplayer.connection_failed.connect(_on_connection_failed)
	scene_multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	if transport:
		transport.close()
	if is_inside_tree():
		get_tree().set_multiplayer(null, get_path())


func _process(_delta: float) -> void:
	if transport:
		transport.poll()
	if mode == Mode.CLIENT and _connect_deadline_ms > 0 and Time.get_ticks_msec() > _connect_deadline_ms:
		_connect_deadline_ms = 0
		_fail("Timed out connecting to host")


# --- Starting -----------------------------------------------------------------------------------

## Solo play (no sockets). `options` like start_host.
func start_solo(options: Dictionary, identity: Dictionary) -> Error:
	return _start_server(Mode.SOLO, OfflineTransport.new(), options, identity)


## Host a world. options: {"world_name": String, "new": bool, "seed": int, "port": int}
func start_host(p_transport: Transport, options: Dictionary, identity: Dictionary) -> Error:
	return _start_server(Mode.HOST, p_transport, options, identity)


func _start_server(p_mode: Mode, p_transport: Transport, options: Dictionary, identity: Dictionary) -> Error:
	mode = p_mode
	transport = p_transport
	local_identity = identity
	var err := transport.host(options)
	if err != OK:
		push_error("Session: host failed: %s" % error_string(err))
		mode = Mode.NONE
		return err
	if transport.peer:
		scene_multiplayer.multiplayer_peer = transport.peer
	else:
		transport.peer_ready.connect(func(p: MultiplayerPeer) -> void: scene_multiplayer.multiplayer_peer = p, CONNECT_ONE_SHOT)
	_create_world()
	err = world.start_as_server(options)
	if err != OK:
		return err
	var info := PlayerInfo.new(1, str(identity.get("player_key", "local:host")), str(identity.get("display_name", "Host")))
	_register(info)
	world.notify_peer_ready(info)
	return OK


func start_client(p_transport: Transport, target: String, identity: Dictionary) -> Error:
	mode = Mode.CLIENT
	transport = p_transport
	local_identity = identity
	_create_world()
	transport.join_failed.connect(_fail)
	transport.peer_ready.connect(func(p: MultiplayerPeer) -> void:
		scene_multiplayer.multiplayer_peer = p
		_connect_deadline_ms = Time.get_ticks_msec() + int(Content.core_config.connect_timeout_s * 1000.0))
	var err := transport.join(target)
	if err != OK:
		mode = Mode.NONE
	return err


func _create_world() -> void:
	# Keep the template alive with the instance. Compatibility can orphan the
	# template sky's radiance textures when it dies before its first render.
	var template := load(WORLD_SCENE) as PackedScene
	world = template.instantiate() as World
	world.set_meta(&"_scene_template", template)
	world.name = GameConstants.WORLD_NODE_NAME
	world.session = self
	add_child(world)
	world_created.emit(world)


## Leave/stop. Hosts save first (unless save=false).
func shutdown(save: bool = true) -> void:
	if _closing:
		return
	_closing = true
	if is_server() and world and save and world.is_configured():
		world.save_service.save_now()
	if scene_multiplayer.multiplayer_peer and not (scene_multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		scene_multiplayer.multiplayer_peer.close()
	scene_multiplayer.multiplayer_peer = null
	if transport:
		transport.close()
	mode = Mode.NONE


# --- Queries ------------------------------------------------------------------------------------

func is_server() -> bool:
	return mode == Mode.HOST or mode == Mode.SOLO


func local_peer_id() -> int:
	return scene_multiplayer.get_unique_id() if scene_multiplayer.has_multiplayer_peer() else 1


func local_player_key() -> String:
	return str(local_identity.get("player_key", ""))


func get_player(peer_id: int) -> PlayerInfo:
	return players.get(peer_id)


func get_player_by_key(player_key: String) -> PlayerInfo:
	for p: PlayerInfo in players.values():
		if p.player_key == player_key:
			return p
	return null


func get_player_key(peer_id: int) -> String:
	var p: PlayerInfo = players.get(peer_id)
	return p.player_key if p else ""


# --- Connection handling -------------------------------------------------------------------------

func _on_connected_to_server() -> void:
	_rpc_register.rpc_id(1, GameConstants.NET_PROTOCOL, local_player_key(), str(local_identity.get("display_name", "Player")))


func _on_connection_failed() -> void:
	_fail("Could not reach host")


func _on_server_disconnected() -> void:
	if _closing:
		return
	disconnected.emit("Host closed the connection")
	shutdown(false)


func _on_peer_connected(_peer_id: int) -> void:
	pass  # Wait for _rpc_register before treating the peer as a player.


func _on_peer_disconnected(peer_id: int) -> void:
	var info: PlayerInfo = players.get(peer_id)
	if info == null:
		return
	if is_server() and world:
		world.notify_peer_left(info)
	players.erase(peer_id)
	player_left.emit(info)
	if is_server():
		_rpc_player_left.rpc(peer_id)


func _fail(reason: String) -> void:
	if mode == Mode.NONE and reason == "":
		return
	connection_failed.emit(reason)
	shutdown(false)


func _register(info: PlayerInfo) -> void:
	print("[Session:%s] player joined: %s (peer %d)" % [Mode.keys()[mode], info.display_name, info.peer_id])
	players[info.peer_id] = info
	player_joined.emit(info)


## Client -> server: "I am <player_key>". Server validates, welcomes and spawns.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_register(protocol: int, player_key: String, display_name: String) -> void:
	if not is_server():
		return
	var peer_id := scene_multiplayer.get_remote_sender_id()
	if protocol != GameConstants.NET_PROTOCOL:
		_reject(peer_id, "Version mismatch (host %d, you %d). Update the game." % [GameConstants.NET_PROTOCOL, protocol])
		return
	if player_key.is_empty() or get_player_by_key(player_key) != null:
		_reject(peer_id, "A player with your id is already in this world.")
		return
	var info := PlayerInfo.new(peer_id, player_key, display_name.left(32))
	var roster: Array = []
	for p: PlayerInfo in players.values():
		roster.append(p.to_data())
	_rpc_welcome.rpc_id(peer_id, world.info, roster, info.to_data())
	_register(info)
	_rpc_player_joined.rpc(info.to_data())
	world.notify_peer_ready(info)


func _reject(peer_id: int, reason: String) -> void:
	_rpc_rejected.rpc_id(peer_id, reason)
	# Give the packet time to leave before dropping the peer.
	get_tree().create_timer(0.5).timeout.connect(func() -> void:
		if scene_multiplayer.has_multiplayer_peer():
			scene_multiplayer.multiplayer_peer.disconnect_peer(peer_id))


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(world_info: Dictionary, roster: Array, me: Dictionary) -> void:
	_connect_deadline_ms = 0
	for d: Variant in roster:
		_register(PlayerInfo.from_data(d))
	_register(PlayerInfo.from_data(me))
	world.configure(world_info)
	connected.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	_fail(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_player_joined(d: Dictionary) -> void:
	var info := PlayerInfo.from_data(d)
	if info.peer_id != local_peer_id() and not players.has(info.peer_id):
		_register(info)


@rpc("authority", "call_remote", "reliable")
func _rpc_player_left(peer_id: int) -> void:
	var info: PlayerInfo = players.get(peer_id)
	if info:
		players.erase(peer_id)
		player_left.emit(info)
