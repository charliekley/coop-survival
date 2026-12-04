extends Node
## `Platform` autoload: player identity and Steam integration.
## OWNER: agent I (Steam). The lead wrote the identity part; Steam init is a stub here.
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


func _ready() -> void:
	_player_key = _resolve_local_key()
	_init_steam()


func _process(_delta: float) -> void:
	if _steam_ready:
		var steam := Engine.get_singleton("Steam")
		steam.call("run_callbacks")


## STUB(agent I): initialize GodotSteam if present (Engine.has_singleton("Steam")).
func _init_steam() -> void:
	_steam_ready = false


func is_steam_ready() -> bool:
	return _steam_ready


func get_player_key() -> String:
	return _player_key


func get_player_name() -> String:
	var n := str(Settings.get_value("player_name", ""))
	if n != "":
		return n
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--name="):
			return arg.get_slice("=", 1)
	return OS.get_environment("USERNAME") if OS.get_environment("USERNAME") != "" else "Survivor"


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
