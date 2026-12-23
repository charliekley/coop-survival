class_name DebugOverlay
extends Label
## F3 overlay: FPS, position, peers, ping, world info.

const REFRESH_INTERVAL := 0.25
## Room for its five lines.
const HEIGHT := 120.0

var session: Session
var _accum: float = 0.0


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_color_override(&"font_color", UiStyle.COLOR_GREEN)
	add_theme_font_size_override(&"font_size", 16)


func _process(delta: float) -> void:
	if not visible:
		return
	_accum += delta
	if _accum >= REFRESH_INTERVAL:
		_accum = 0.0
		text = build_text()


func build_text() -> String:
	var lines := PackedStringArray()
	lines.append("FPS: %d" % Engine.get_frames_per_second())
	if session == null or session.world == null:
		return "\n".join(lines)
	var w := session.world
	var p := w.get_local_player() if w.players != null else null
	if p != null:
		lines.append("Pos: %.1f %.1f %.1f" % [p.global_position.x, p.global_position.y, p.global_position.z])
	lines.append("World: %s  seed %s" % [w.info.get("world_name", "?"), w.info.get("seed", "?")])
	lines.append("Mode: %s  peers: %d" % [Session.Mode.keys()[session.mode], session.players.size()])
	var ping := get_ping_ms()
	if ping >= 0:
		lines.append("Ping: %d ms" % ping)
	return "\n".join(lines)


## Round-trip time to the host in ms for ENet clients, else -1.
func get_ping_ms() -> int:
	if session == null or session.mode != Session.Mode.CLIENT or session.scene_multiplayer == null:
		return -1
	var peer := session.scene_multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null:
		return -1
	var host_peer := peer.get_peer(1)
	return int(host_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if host_peer != null else -1
