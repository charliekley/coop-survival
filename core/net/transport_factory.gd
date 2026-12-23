class_name TransportFactory
extends RefCounted
## Creates transports by kind. Steam is created by name through the SteamTransport script so that
## the game still runs when the GodotSteam addon is not installed.

const STEAM_TRANSPORT_PATH := "res://net/steam/steam_transport.gd"


static func create(kind: String) -> Transport:
	match kind:
		"offline":
			return OfflineTransport.new()
		"enet":
			return EnetTransport.new()
		"steam":
			if not steam_available():
				return null
			var script: Script = load(STEAM_TRANSPORT_PATH)
			return script.new() if script else null
	push_error("Unknown transport kind '%s'" % kind)
	return null


static func steam_available() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var platform: Node = tree.root.get_node_or_null(^"Platform") if tree else null
	return platform != null and bool(platform.call("is_steam_ready"))
