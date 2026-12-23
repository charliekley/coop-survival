class_name WorldService
extends Node
## Base class for every gameplay system that lives under World/Services.
## The World calls these hooks in child order; override what you need.
##
## AUTHORITY: the server (host) owns all state. Clients call `request_*` methods, which RPC to the
## server; the server validates using `sender_key()` and then mutates and replicates.
## See docs/ARCHITECTURE.md "Authority rules".

## Set by World before _ready.
var world: World


## Persistent services return a unique key (e.g. "inventory"); "" = not saved.
func get_save_key() -> String:
	return ""


## Server only. Return JSON-safe data (no Vector3/Objects: use Codec).
func serialize() -> Dictionary:
	return {}


## Server only. Called once after configure, before any player is spawned.
func deserialize(_data: Dictionary) -> void:
	pass


## Everyone. The world info (seed, name...) is known; build seed-dependent things here.
func on_world_configured() -> void:
	pass


## Server only. A player finished joining (also called for the host's own player).
## Send them snapshots of your state here (rpc_id(info.peer_id, ...)).
func on_peer_ready(_info: PlayerInfo) -> void:
	pass


## Server only. A player left; store anything you need to restore when they rejoin.
func on_peer_left(_info: PlayerInfo) -> void:
	pass


# --- Helpers --------------------------------------------------------------------------------------

func is_server() -> bool:
	return world != null and world.is_server()


## Peer id of the caller inside an RPC handler (1 when the host calls its own request locally).
func sender_peer() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else multiplayer.get_unique_id()


## Player key of the caller inside an RPC handler ("" if unknown => reject the request).
func sender_key() -> String:
	return world.session.get_player_key(sender_peer()) if world and world.session else ""


## Peer id for a player key, or 0 if that player is not connected.
func peer_for_key(player_key: String) -> int:
	if world == null or world.session == null:
		return 0
	var p := world.session.get_player_by_key(player_key)
	return p.peer_id if p else 0


func local_player_key() -> String:
	return world.session.local_player_key() if world and world.session else ""
