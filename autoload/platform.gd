extends Node
## `Platform` autoload: player identity and Steam integration.
## OWNER: agent I (Steam).
##
## Identity: `get_player_key()` is the stable id used to key per-player save data.
##   - Steam running: "steam:<steam_id64>"
##   - otherwise:     "local:<uuid>" stored in the profile dir (use --profile=NAME to run two
##                    instances on one PC with different identities), or --player-key=KEY.
##
## Steam must be OPTIONAL: when the GodotSteam addon is missing or Steam isn't running, the game
## runs normally with ENet/solo and `is_steam_ready()` returns false.

## Steam asked us to join a lobby (friend invite / overlay "Join Game" / +connect_lobby).
signal lobby_join_requested(lobby_id: int)

var _player_key: String = ""
var _steam_ready: bool = false
var _steam: Object
var _steam_override: Object
var _use_override: bool = false
var _steam_status: String = "GodotSteam addon not installed"
var _steam_id: int = 0
var _steam_name: String = ""


func _ready() -> void:
	_player_key = _resolve_local_key()
	_init_steam()
	if _steam_ready:
		var lobby_id := parse_connect_lobby(OS.get_cmdline_args())
		if lobby_id > 0:
			announce_lobby_after_delay(lobby_id)


func _process(_delta: float) -> void:
	if _steam_ready and is_instance_valid(_steam):
		_steam.call("run_callbacks")


## Tests: inject a fake Steam object (or null for "addon absent") before the node is ready,
## or call `_init_steam()` again afterwards.
func set_steam_for_tests(obj: Object) -> void:
	_steam_override = obj
	_use_override = true


func _init_steam() -> void:
	_steam_ready = false
	_steam = null
	_steam_id = 0
	_steam_name = ""
	var steam: Object = _steam_override if _use_override else _find_singleton()
	if steam == null:
		_steam_status = "GodotSteam addon not installed"
		print("Platform: GodotSteam addon not installed; Steam features disabled")
		return
	var app_id := _read_app_id()
	var failure := _try_init(steam, app_id)
	if failure != "":
		_steam_status = "Steam not running"
		push_warning("Platform: GodotSteam is installed but Steam init failed (%s). Start Steam and restart the game; using local identity." % failure)
		return
	_steam = steam
	_steam_id = int(steam.call("getSteamID"))
	_steam_name = str(steam.call("getPersonaName")) if steam.has_method("getPersonaName") else ""
	_steam_ready = true
	_steam_status = "Steam: connected as %s" % (_steam_name if _steam_name != "" else str(_steam_id))
	if not _has_explicit_player_key():
		_player_key = "steam:%d" % _steam_id
	if steam.has_signal("join_requested") and not steam.is_connected("join_requested", _on_join_requested):
		steam.connect("join_requested", _on_join_requested)


## Returns "" on success, otherwise a reason. Supports steamInitEx (new) and steamInit (old).
func _try_init(steam: Object, app_id: int) -> String:
	if steam.has_method("steamInitEx"):
		var r: Variant = steam.call("steamInitEx", false, app_id)
		if r is Dictionary:
			var d := r as Dictionary
			if int(d.get("status", -1)) != SteamConstants.INIT_STATUS_OK:
				return str(d.get("verbal", "status %s" % str(d.get("status"))))
	elif steam.has_method("steamInit"):
		var r2: Variant = steam.call("steamInit", false, app_id)
		if r2 is Dictionary:
			var st := int((r2 as Dictionary).get("status", -1))
			if st != SteamConstants.INIT_STATUS_OK and st != SteamConstants.INIT_STATUS_OK_LEGACY:
				return str((r2 as Dictionary).get("verbal", "status %d" % st))
	# Otherwise the addon may have initialised itself (embedded callbacks); verify below.
	if not steam.has_method("getSteamID") or int(steam.call("getSteamID")) <= 0:
		return "no Steam user (is the Steam client running and logged in?)"
	if steam.has_method("loggedOn") and not bool(steam.call("loggedOn")):
		return "Steam client is offline"
	return ""


func _has_explicit_player_key() -> bool:
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--player-key="):
			return true
	return false


func _find_singleton() -> Object:
	if Engine.has_singleton(SteamConstants.SINGLETON_NAME):
		return Engine.get_singleton(SteamConstants.SINGLETON_NAME)
	return null


## steam_appid.txt next to the executable (or project) overrides the dev App ID.
func _read_app_id() -> int:
	for dir: String in [OS.get_executable_path().get_base_dir(), ProjectSettings.globalize_path("res://")]:
		var path := dir.path_join(SteamConstants.APPID_FILE)
		if FileAccess.file_exists(path):
			var id := FileAccess.get_file_as_string(path).strip_edges().to_int()
			if id > 0:
				return id
	return SteamConstants.DEV_APP_ID


func _on_join_requested(lobby_id: int, _friend_id: int = 0) -> void:
	lobby_join_requested.emit(lobby_id)


## "+connect_lobby <id>" (also "+connect_lobby=<id>") -> lobby id, 0 if absent/invalid.
static func parse_connect_lobby(args: PackedStringArray) -> int:
	for i in args.size():
		var a := args[i]
		if a == SteamConstants.CONNECT_LOBBY_ARG and i + 1 < args.size():
			return maxi(0, args[i + 1].strip_edges().to_int())
		if a.begins_with(SteamConstants.CONNECT_LOBBY_ARG + "="):
			return maxi(0, a.get_slice("=", 1).strip_edges().to_int())
	return 0


## Emits lobby_join_requested after the main menu had time to appear.
func announce_lobby_after_delay(lobby_id: int, delay_s: float = SteamConstants.STARTUP_JOIN_DELAY_S) -> void:
	await get_tree().create_timer(delay_s).timeout
	lobby_join_requested.emit(lobby_id)


func is_steam_ready() -> bool:
	return _steam_ready


func get_steam() -> Object:
	return _steam if _steam_ready else null


func get_steam_id() -> int:
	return _steam_id


func get_steam_status_text() -> String:
	return _steam_status


func get_player_key() -> String:
	return _player_key


func get_player_name() -> String:
	var n := str(Settings.get_value("player_name", ""))
	if n != "":
		return n
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--name="):
			return arg.get_slice("=", 1)
	if _steam_name != "":
		return _steam_name
	return default_name(OS.get_environment("USERNAME"), OS.get_environment("USER"), Settings.profile_name())


## OS account name (Windows USERNAME, else USER) or "Survivor", plus the profile when running two
## local instances so they can tell each other apart ("Charlie (p2)").
static func default_name(username: String, user: String, profile: String) -> String:
	var n := username if username != "" else user
	if n == "":
		n = "Survivor"
	return n if profile == "" else "%s (%s)" % [n, profile]


func get_identity() -> Dictionary:
	return {"player_key": get_player_key(), "display_name": get_player_name()}


func _resolve_local_key() -> String:
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--player-key="):
			return arg.get_slice("=", 1)
	var path := Settings.profile_dir().path_join("local_id.txt")
	if FileAccess.file_exists(path):
		var existing := FileAccess.get_file_as_string(path).strip_edges()
		if existing != "":
			return "local:" + existing
	var bytes := Crypto.new().generate_random_bytes(16)
	var id := bytes.hex_encode()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(id)
	return "local:" + id
