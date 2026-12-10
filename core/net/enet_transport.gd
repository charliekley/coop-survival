class_name EnetTransport
extends Transport
## Direct IP over ENet. Used for development, automated tests and LAN play.

var _port: int = 0
var _address: String = ""


func get_kind() -> String:
	return "enet"


func host(options: Dictionary) -> Error:
	_port = int(options.get("port", Content.core_config.default_port))
	var enet := ENetMultiplayerPeer.new()
	# "bind" (e.g. "127.0.0.1") keeps tests on loopback so Windows Firewall doesn't prompt mid-run.
	var bind := str(options.get("bind", ""))
	if bind != "":
		enet.set_bind_ip(bind)
	var err := enet.create_server(_port, int(options.get("max_players", Content.core_config.max_players)))
	if err != OK:
		return err
	peer = enet
	host_ready.emit(get_join_info())
	return OK


func join(target: String) -> Error:
	var parsed := parse_target(target, Content.core_config.default_port)
	_address = parsed[0]
	_port = parsed[1]
	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_client(_address, _port)
	if err != OK:
		join_failed.emit("Could not create ENet client (%s)" % error_string(err))
		return err
	peer = enet
	peer_ready.emit(peer)
	return OK


func get_join_info() -> String:
	var ip := "127.0.0.1"
	for a: String in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
			ip = a
			break
	return "%s:%d" % [ip, _port]


## "host:port" / "host" / "[::1]:port" -> [host, port]
static func parse_target(target: String, default_port: int) -> Array:
	var t := target.strip_edges()
	if t.is_empty():
		return ["127.0.0.1", default_port]
	if t.begins_with("["):
		var close := t.find("]")
		var h := t.substr(1, close - 1)
		var rest := t.substr(close + 1)
		return [h, int(rest.trim_prefix(":")) if rest.begins_with(":") else default_port]
	if t.count(":") == 1:
		var parts := t.split(":")
		return [parts[0], int(parts[1]) if parts[1].is_valid_int() else default_port]
	return [t, default_port]
