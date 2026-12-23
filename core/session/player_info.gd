class_name PlayerInfo
extends RefCounted
## A connected player as known by the Session. `player_key` is the stable identity used for saves
## ("steam:<id>" on Steam, "local:<uuid>" otherwise); `peer_id` changes every connection.

var peer_id: int = 0
var player_key: String = ""
var display_name: String = ""


func _init(p_peer: int = 0, p_key: String = "", p_name: String = "") -> void:
	peer_id = p_peer
	player_key = p_key
	display_name = p_name


func to_data() -> Dictionary:
	return {"peer_id": peer_id, "player_key": player_key, "display_name": display_name}


static func from_data(d: Dictionary) -> PlayerInfo:
	return PlayerInfo.new(int(d.get("peer_id", 0)), str(d.get("player_key", "")), str(d.get("display_name", "")))
