@abstract
class_name Transport
extends RefCounted
## Network transport abstraction. A transport produces a MultiplayerPeer that the Session plugs
## into its SceneMultiplayer; everything above (RPCs, spawners, synchronizers) is transport-agnostic.
##
## Implementations: OfflineTransport (solo), EnetTransport (direct IP/LAN/tests), SteamTransport
## (net/steam/, Steam relay + lobbies). Create via TransportFactory.

## Emitted when a hosted session becomes joinable. `join_info` is what a friend needs to join
## (an "ip:port" string for ENet, a lobby code for Steam).
signal host_ready(join_info: String)
## Emitted when join() could not even start or the lobby lookup failed.
signal join_failed(reason: String)
## Emitted when join() resolved the target and the MultiplayerPeer is ready (client side).
## Steam needs async lobby lookups before a peer exists, so peers can arrive late.
signal peer_ready(peer: MultiplayerPeer)

var peer: MultiplayerPeer


## Short id: "offline", "enet", "steam".
@abstract func get_kind() -> String


## Start hosting. `options` may contain "port", "max_players", "world_name", "lobby_public".
## Synchronous transports set `peer` and return OK; async ones return OK and emit peer_ready later.
@abstract func host(options: Dictionary) -> Error


## Join a host. `target` is transport specific: "ip[:port]" for ENet, a lobby code/id for Steam.
## On success `peer_ready` is emitted (possibly immediately, possibly after a lookup).
@abstract func join(target: String) -> Error


## Called every frame by the Session (for transports that need polling, e.g. Steam callbacks).
func poll() -> void:
	pass


func close() -> void:
	if peer:
		peer.close()
	peer = null


## Human-readable string a host can share ("192.168.1.5:24565", lobby code...).
func get_join_info() -> String:
	return ""


## True if the platform overlay can invite friends (Steam).
func supports_invites() -> bool:
	return false


func invite_friends() -> void:
	pass
