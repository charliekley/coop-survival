class_name NetTest
extends GutTest
## Base class for tests that need running worlds. Creates host/client Sessions IN THIS PROCESS,
## each with its own SceneMultiplayer, talking over real ENet on localhost.
##
##   var host := await start_host()             # host + world (+ host player)
##   var client := await join_client(host)       # client connected and configured
##   await wait_frames(10)
##   host.world.inventory.server_give(client_key(client), "copper_ore", 3)
##
## Every session uses a throwaway save root; everything is freed in after_each.

var sessions: Array[Session] = []
var save_root: String = ""
var _port: int = 0
static var _port_counter: int = 0


func before_each() -> void:
	save_root = "user://test_saves/%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	_port_counter += 1
	_port = 26000 + (OS.get_process_id() % 500) * 4 + (_port_counter % 4)


func after_each() -> void:
	for s: Session in sessions:
		if is_instance_valid(s):
			s.shutdown(false)
			s.queue_free()
	sessions.clear()
	await wait_physics_frames(3)
	# Used drones register their item in the global Content; later tests must see only the shipped items.
	DroneCharge.clear_cache()
	_rm_rf(save_root)


func new_session(label: String) -> Session:
	var s := Session.new()
	s.name = "%s_%d" % [label, sessions.size()]
	s.save_root = save_root
	s.headless_local_player = true
	s.visuals_enabled = false
	get_tree().root.add_child(s)
	sessions.append(s)
	return s


## Starts an ENet host (or solo with solo=true). options are passed to Session.start_host.
func start_host(options: Dictionary = {}, player_key: String = "local:host", solo: bool = false) -> Session:
	var s := new_session("Host")
	var opts := {"world_name": "test_world", "new": true, "seed": 1234, "port": _port, "bind": "127.0.0.1"}
	opts.merge(options, true)
	var identity := {"player_key": player_key, "display_name": "Host"}
	var err := s.start_solo(opts, identity) if solo else s.start_host(EnetTransport.new(), opts, identity)
	assert_eq(err, OK, "host started")
	await wait_physics_frames(2)
	return s


func join_client(host: Session, player_key: String = "local:client", timeout_s: float = 8.0) -> Session:
	var s := new_session("Client")
	var identity := {"player_key": player_key, "display_name": player_key.get_slice(":", 1)}
	var err := s.start_client(EnetTransport.new(), "127.0.0.1:%d" % _port, identity)
	assert_eq(err, OK, "client started")
	var ok: bool = await wait_until(func() -> bool:
		return s.world != null and s.world.is_configured() and host.players.size() > 0 \
			and host.get_player_by_key(player_key) != null, timeout_s, "client connected")
	assert_true(ok, "client %s connected" % player_key)
	# Let spawns/snapshots arrive.
	await wait_until(func() -> bool:
		return s.world.players.get_local_player() != null, timeout_s, "local player spawned")
	return s


func client_key(s: Session) -> String:
	return s.local_player_key()


## Wait until `cond` is true or timeout; returns the final value.
func eventually(cond: Callable, timeout_s: float = 5.0, msg: String = "") -> bool:
	return await wait_until(cond, timeout_s, msg)


static func _rm_rf(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)
	for sub: String in d.get_directories():
		_rm_rf(path.path_join(sub))
	DirAccess.remove_absolute(path)
