extends GutTest

var platform: Node


func _make(steam: Object, inject: bool = true) -> Node:
	platform = (load("res://autoload/platform.gd") as GDScript).new() as Node
	if inject:
		platform.call("set_steam_for_tests", steam)
	add_child_autofree(platform)
	return platform


func test_init_success() -> void:
	var fs := FakeSteam.new()
	_make(fs)
	assert_true(platform.call("is_steam_ready"))
	assert_eq(platform.call("get_player_key"), "steam:76561198000000001")
	assert_eq(platform.call("get_steam_id"), 76561198000000001)
	assert_eq(platform.call("get_steam_status_text"), "Steam: connected as Alice")
	assert_eq(platform.call("get_steam"), fs)
	assert_eq(fs.find_call("steamInitEx")[2], SteamConstants.DEV_APP_ID)


func test_callbacks_run_every_frame() -> void:
	var fs := FakeSteam.new()
	_make(fs)
	platform.call("_process", 0.016)
	platform.call("_process", 0.016)
	assert_eq(fs.callbacks_run, 2)


func test_init_failure_keeps_local_identity() -> void:
	var fs := FakeSteam.new()
	fs.init_status = 2
	_make(fs)
	assert_false(platform.call("is_steam_ready"))
	assert_true(str(platform.call("get_player_key")).begins_with("local:"))
	assert_eq(platform.call("get_steam_status_text"), "Steam not running")
	assert_null(platform.call("get_steam"))
	assert_push_warning_count(1)


func test_addon_absent() -> void:
	_make(null)
	assert_false(platform.call("is_steam_ready"))
	assert_eq(platform.call("get_steam_status_text"), "GodotSteam addon not installed")


func test_name_from_persona() -> void:
	_make(FakeSteam.new())
	var saved: Variant = Settings.get_value("player_name", "")
	Settings.set_value("player_name", "")
	assert_eq(platform.call("get_player_name"), "Alice")
	Settings.set_value("player_name", "Custom")
	assert_eq(platform.call("get_player_name"), "Custom")
	Settings.set_value("player_name", saved)


func test_join_requested_signal() -> void:
	var fs := FakeSteam.new()
	_make(fs)
	watch_signals(platform)
	fs.join_requested.emit(12345, 99)
	assert_signal_emitted_with_parameters(platform, "lobby_join_requested", [12345])


func test_parse_connect_lobby() -> void:
	var p := load("res://autoload/platform.gd") as GDScript
	assert_eq(p.call("parse_connect_lobby", PackedStringArray(["game.exe", "+connect_lobby", "109775241000000001"])), 109775241000000001)
	assert_eq(p.call("parse_connect_lobby", PackedStringArray(["+connect_lobby=42"])), 42)
	assert_eq(p.call("parse_connect_lobby", PackedStringArray(["--host"])), 0)
	assert_eq(p.call("parse_connect_lobby", PackedStringArray(["+connect_lobby"])), 0)


func test_startup_lobby_announced_after_delay() -> void:
	_make(FakeSteam.new())
	watch_signals(platform)
	platform.call("announce_lobby_after_delay", 77, 0.05)
	assert_signal_not_emitted(platform, "lobby_join_requested")
	await wait_seconds(0.15)
	assert_signal_emitted_with_parameters(platform, "lobby_join_requested", [77])


func test_default_name_tells_local_instances_apart() -> void:
	assert_eq(Platform.default_name("Charlie", "", ""), "Charlie")
	assert_eq(Platform.default_name("", "charlie", "p2"), "charlie (p2)")
	assert_eq(Platform.default_name("", "", ""), "Survivor")
	assert_eq(Platform.default_name("", "", "p1"), "Survivor (p1)")
