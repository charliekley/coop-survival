extends Node
## `App` autoload: top-level flow (main menu <-> in game) and command-line launch options.
## Holds the ONE Session used by the real game (tests create their own Sessions directly).
##
## Command line (after `--` when launching from the editor/exe):
##   --solo                 start solo immediately          --world=NAME   world to load/create
##   --host                 host via ENet                   --new          force a new world
##   --join=IP[:PORT]       join via ENet                   --seed=N       seed for new worlds
##   --steam-host           host via Steam lobby            --steam-join=LOBBY_CODE
##   --profile=NAME         separate settings/identity (run two instances on one PC)
##   --name=NAME            display name                    --player-key=KEY  override identity
##   --port=N               ENet port
##   --cheats               host-only playtest keys F6-F12 (see ui/components/dev_cheats.gd)
##   --selftest             load all content, print a summary and exit (CI check of exported builds)

signal session_started(session: Session)
signal session_ended(reason: String)

const MAIN_MENU_SCENE := "res://ui/main_menu.tscn"
const GAME_UI_SCENE := "res://ui/game_ui.tscn"
const DEV_WORLD_NAME := "dev"
const STATIC_CACHE_SCRIPTS: Array[String] = ["res://ui/item_icons.gd", "res://ui/ui_style.gd",
	"res://game/environment/audio/sfx.gd",
	"res://game/environment/prop_model.gd",
	"res://game/environment/rock_scatter.gd",
	"res://game/building/structure_piece.gd",
	"res://game/unlocks/salvage_model.gd",
	"res://game/power/field_station.gd",
	"res://game/power/recycler.gd",
	"res://game/power/research_terminal.gd",
	"res://game/power/mod_bench.gd",
	"res://game/power/base_console.gd",
	"res://game/power/weather_station.gd",
	"res://game/power/logistics_terminal.gd",
	"res://game/power/crate_highlight.gd",
	"res://game/power/atmospheric_processor.gd",
	"res://game/power/genetics_lab.gd",
	"res://game/power/field_shelter.gd",
	"res://game/farming/seed_genes.gd",
	"res://game/survival/backpack.gd",
	"res://game/player/viewmodel_arm.gd",
	"res://game/creatures/creature_model.gd",
	"res://game/creatures/shapes/mantis_shape.gd",
	"res://game/vehicles/vehicle_visual.gd",
	"res://game/vehicles/crawler_visual.gd",
	"res://game/drone/drone_charge.gd"]

var session: Session
var main_root: Node
var _menu: Node
var _game_ui: Node
var _args: Dictionary = {}
## Set by the menu's Dev Mode button: cheats on for this game, cleared on return to the menu.
var _dev_mode: bool = false
## Shown once by the first main menu after a crash (see CrashGuard).
var _crash_message: String = ""


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	_args = parse_args(OS.get_cmdline_user_args() + OS.get_cmdline_args())
	Settings.changed.connect(_on_setting_changed)
	Platform.lobby_join_requested.connect(func(lobby_id: int) -> void: join("steam", str(lobby_id)))


func _exit_tree() -> void:
	# Static caches outlive the scene tree; release them so exit is leak-free. Loaded by path because
	# autoloads compile before (and must not depend on) game/UI classes.
	for path: String in STATIC_CACHE_SCRIPTS:
		var script := load(path) as Script
		if script != null and script.has_method("clear_cache"):
			script.call("clear_cache")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if session:
			if is_instance_valid(session) and session.is_server() and session.world != null and session.world.is_configured():
				if session.world.save_service.save_now() != OK:
					return
			session.shutdown(false)
			_mark_clean()
		get_tree().quit()


## True when the game was launched with `--NAME` (e.g. "cheats").
func has_arg(arg_name: String) -> bool:
	return _args.has(arg_name)


## Playtest cheats are on: launched with `--cheats`, or started from the menu's Dev Mode button.
func cheats_enabled() -> bool:
	return _dev_mode or has_arg("cheats")


## Dev Mode is offered only in the editor and debug exports, never in release builds.
static func dev_mode_available() -> bool:
	return OS.is_debug_build()


static func parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for a: String in args:
		if not a.begins_with("--"):
			continue
		var kv := a.substr(2)
		var eq := kv.find("=")
		if eq >= 0:
			out[kv.substr(0, eq)] = kv.substr(eq + 1)
		else:
			out[kv] = true
	return out


## Called by scenes/main.gd once the main scene is ready.
func boot(root: Node) -> void:
	main_root = root
	if _args.has("selftest"):
		_selftest()
		return
	_check_last_run()
	var world_name := str(_args.get("world", DEV_WORLD_NAME))
	var opts := {"world_name": world_name, "new": _args.has("new")}
	if _args.has("seed"):
		opts["seed"] = int(_args["seed"])
	if _args.has("port"):
		opts["port"] = int(_args["port"])
	if _args.has("solo"):
		start_solo(opts)
	elif _args.has("host"):
		host("enet", opts)
	elif _args.has("join"):
		join("enet", str(_args["join"]))
	elif _args.has("steam-host"):
		host("steam", opts)
	elif _args.has("steam-join"):
		join("steam", str(_args["steam-join"]))
	else:
		show_main_menu()


## After a lost graphics device: start on safer graphics and say so in the menu.
func _check_last_run() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var kind := CrashGuard.take_last_crash(Settings.profile_dir())
	var level := int(Settings.get_value("safe_graphics"))
	var old := CrashGuard.is_old_driver(RenderingServer.get_video_adapter_api_version(),
		RenderingServer.get_current_rendering_method())
	if kind == CrashGuard.Kind.GPU_LOST:
		level = CrashGuard.next_level(level, old)
		Settings.set_value("safe_graphics", level)
	_crash_message = CrashGuard.message(kind, level, old)


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "safe_graphics":
		CrashGuard.write_renderer(int(value))


func _mark_clean() -> void:
	if DisplayServer.get_name() != "headless":
		CrashGuard.mark_clean(Settings.profile_dir())


## --selftest: verify an exported build can load all content, then quit (used by CI).
func _selftest() -> void:
	var errs := Content.validate_all()
	print("SELFTEST items=%d recipes=%d blueprints=%d pieces=%d errors=%d" % [Content.items.size(), Content.recipes.size(), Content.blueprints.size(), Content.build_pieces.size(), errs.size()])
	for e: String in errs:
		printerr(e)
	get_tree().quit(1 if errs.size() > 0 or Content.items.is_empty() else 0)


func show_main_menu(message: String = "") -> void:
	_clear_game()
	_dev_mode = false
	if ResourceLoader.exists(MAIN_MENU_SCENE):
		_menu = (load(MAIN_MENU_SCENE) as PackedScene).instantiate()
		main_root.add_child(_menu)
		if message == "":
			message = _crash_message
		_crash_message = ""
		if message != "" and _menu.has_method("show_message"):
			_menu.call("show_message", message)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Menu Dev Mode: solo on the "dev" world with the playtest cheats on.
func start_dev() -> Error:
	_dev_mode = true
	return start_solo({"world_name": DEV_WORLD_NAME, "new": false})


func start_solo(options: Dictionary) -> Error:
	var s := _new_session()
	var err := s.start_solo(options, Platform.get_identity())
	return _after_start(s, err)


## kind: "enet" or "steam". options: {"world_name", "new", "seed", "port"}
func host(kind: String, options: Dictionary) -> Error:
	var t := TransportFactory.create(kind)
	if t == null:
		show_main_menu("Steam is not available. Is Steam running?" if kind == "steam" else "Transport unavailable")
		return ERR_UNAVAILABLE
	var s := _new_session()
	var err := s.start_host(t, options, Platform.get_identity())
	return _after_start(s, err)


func join(kind: String, target: String) -> Error:
	var t := TransportFactory.create(kind)
	if t == null:
		show_main_menu("Steam is not available. Is Steam running?" if kind == "steam" else "Transport unavailable")
		return ERR_UNAVAILABLE
	var s := _new_session()
	s.connection_failed.connect(func(reason: String) -> void: _end_session("Could not join: " + reason))
	var err := s.start_client(t, target, Platform.get_identity())
	return _after_start(s, err)


## Leave the current game (hosts save first) and return to the menu.
func leave(message: String = "", save := true) -> void:
	if session:
		session.shutdown(save)
	_end_session(message)


func _new_session() -> Session:
	_clear_game()
	session = Session.new()
	session.name = "Session"
	main_root.add_child(session)
	session.disconnected.connect(func(reason: String) -> void: _end_session(reason))
	return session


func _after_start(s: Session, err: Error) -> Error:
	if err != OK:
		_end_session("Failed to start: %s" % error_string(err))
		return err
	if ResourceLoader.exists(GAME_UI_SCENE):
		_game_ui = (load(GAME_UI_SCENE) as PackedScene).instantiate()
		main_root.add_child(_game_ui)
		if _game_ui.has_method("bind_session"):
			_game_ui.call("bind_session", s)
	if DisplayServer.get_name() != "headless":
		CrashGuard.mark_running(Settings.profile_dir())
	session_started.emit(s)
	return OK


func _end_session(reason: String) -> void:
	session_ended.emit(reason)
	show_main_menu(reason)


func _clear_game() -> void:
	for n: Node in [_menu, _game_ui]:
		if is_instance_valid(n):
			n.queue_free()
	_menu = null
	_game_ui = null
	if is_instance_valid(session):
		session.shutdown(false)
		session.queue_free()
		_mark_clean()
	session = null
