class_name OfflineTransport
extends Transport
## Solo play: no sockets. multiplayer.is_server() is true and the local peer id is 1,
## so every RPC with "call_local" still works.


func get_kind() -> String:
	return "offline"


func host(_options: Dictionary) -> Error:
	peer = OfflineMultiplayerPeer.new()
	host_ready.emit("")
	return OK


func join(_target: String) -> Error:
	join_failed.emit("Offline transport cannot join")
	return ERR_UNAVAILABLE
