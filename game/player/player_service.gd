class_name PlayerService
extends WorldService
## Spawns/despawns player avatars and remembers each player's last position by player_key.
## OWNER: agent A (player). Contract documented in docs/ARCHITECTURE.md.

signal player_spawned(player: Player)
signal local_player_spawned(player: Player)
signal player_despawned(player_key: String)

const PLAYER_SCENE := "res://game/player/player.tscn"

## player_key -> {"pos": [x,y,z], "yaw": float, "name": String}
var records: Dictionary = {}
var container: Node3D


func _ready() -> void:
	container = world.make_entity_container("Players", _spawn_player)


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


func on_peer_left(info: PlayerInfo) -> void:
	var p := get_player_node(info.peer_id)
	if p:
		_record(p)
		p.queue_free()
	player_despawned.emit(info.player_key)


func _record(p: Player) -> void:
	records[p.player_key] = {"pos": Codec.v3(p.global_position), "yaw": p.rotation.y, "name": p.display_name}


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
	return get_player_node(multiplayer.get_unique_id()) if container else null


func get_all_players() -> Array[Player]:
	var out: Array[Player] = []
	if container:
		for c: Node in container.get_children():
			if c is Player and not c.is_queued_for_deletion():
				out.append(c)
	return out


## Server: move a player (respawn, debug). Position authority is the owning peer, so ask it.
func server_teleport(player_key: String, pos: Vector3) -> void:
	var p := get_player_by_key(player_key)
	if p:
		p.teleport.rpc_id(p.peer_id, pos)
