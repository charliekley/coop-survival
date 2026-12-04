class_name FakeSteamPeer
extends OfflineMultiplayerPeer
## Stands in for SteamMultiplayerPeer (same create_host / create_client names).

var hosted_port: int = -1
var client_target: int = 0


func create_host(virtual_port: int = 0) -> Error:
	hosted_port = virtual_port
	return OK


func create_client(host_steam_id: int, _virtual_port: int = 0) -> Error:
	client_target = host_steam_id
	return OK
