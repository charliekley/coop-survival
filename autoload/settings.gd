extends Node
## `Settings` autoload: user preferences persisted in user://settings.cfg (per profile).
## Global on purpose: settings belong to the person at this PC, not to a session.
## Graphics presets are applied by the environment (agent F) listening to `changed`.

signal changed(key: String, value: Variant)

const DEFAULTS: Dictionary = {
	"player_name": "",
	"suit_color": "orange",  # SuitPalette id; your accent colour as other players see it
	"mouse_sensitivity": 1.0,
	"invert_y": false,
	"fov": 80.0,
	"camera_motion": true,  # head bob, sprint FOV kick, landing dip
	"show_hints": true,  # HUD guidance: pod directives and the objective card (progress still tracks)
	"graphics_preset": "medium",  # "low" | "medium" | "high" (Low on integrated GPUs until chosen)
	"safe_graphics": 0,  # CrashGuard.Level; raised by itself after the graphics driver resets
	"adaptive_resolution": true,  # lower the 3D resolution while the frame rate stays low
	"fullscreen": false,
	"vol_master": 1.0,
	"vol_music": 0.8,
	"vol_sfx": 1.0,
	"vol_ambient": 0.8,
	"last_join_address": "127.0.0.1",
	"last_world": "",
}

var _values: Dictionary = {}
var _path: String = "user://settings.cfg"


func _ready() -> void:
	_path = profile_dir().path_join("settings.cfg")
	load_settings()
	_apply_audio()
	if bool(get_value("fullscreen", false)) and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


## Settings live in the profile dir so two local instances (--profile=p2) don't share them.
func profile_dir() -> String:
	var profile := profile_name()
	return "user://" if profile == "" else "user://profiles/%s" % profile.validate_filename()


## The --profile=NAME argument, or "" when none was given.
func profile_name() -> String:
	var profile := ""
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--profile="):
			profile = arg.get_slice("=", 1)
	return profile


func get_value(key: String, default_value: Variant = null) -> Variant:
	if _values.has(key):
		return _values[key]
	if key == "graphics_preset":
		return default_graphics_preset(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
			if GpuInfo.is_integrated_gpu() else RenderingServer.get_video_adapter_type())
	return DEFAULTS.get(key, default_value)


## Until the player picks one, laptops and other integrated GPUs start on Low.
static func default_graphics_preset(adapter_type: int) -> String:
	if adapter_type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return "low"
	return str(DEFAULTS["graphics_preset"])


func set_value(key: String, value: Variant) -> void:
	_values[key] = value
	if key.begins_with("vol_"):
		_apply_audio()
	if key == "fullscreen":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)
	changed.emit(key, value)
	save_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return
	for key: String in cfg.get_section_keys("settings") if cfg.has_section("settings") else PackedStringArray():
		_values[key] = cfg.get_value("settings", key)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for key: String in _values:
		cfg.set_value("settings", key, _values[key])
	DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
	cfg.save(_path)


func _apply_audio() -> void:
	for pair: Array in [["Master", "vol_master"], ["Music", "vol_music"], ["SFX", "vol_sfx"], ["Ambient", "vol_ambient"]]:
		var idx := AudioServer.get_bus_index(pair[0])
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, float(get_value(pair[1], 1.0)))))
