class_name CrashGuard
extends RefCounted
## Notices when the last run died in the graphics driver, so the next one starts on safer graphics.
##
## Entering a world leaves a marker file that every normal exit removes. If the marker is still there
## at the next launch, the previous run's log says why: a lost GPU device, another engine crash, or
## nothing at all (the editor's Stop button, a power cut), which is ignored.
##
## Each lost device raises the "safe_graphics" setting one step (see Level). COMPATIBILITY needs a
## different renderer, which Godot can only choose at startup: it is read from RENDERER_FILE, the
## project's `application/config/project_settings_override`.

enum Kind { NONE, CRASH, GPU_LOST }
enum Level { OFF, SAFE, COMPATIBILITY }

const MARKER_FILE := "world_running.cfg"
const RENDERER_FILE := "user://renderer.cfg"
const LOG_DIR := "user://logs"
const LIVE_LOG := "godot.log"
const COMPATIBILITY_METHOD := "gl_compatibility"
const GPU_LOST_MARKS: PackedStringArray = ["device was lost", "Device lost", "DXGI_ERROR_DEVICE"]
const CRASH_MARK := "CrashHandlerException"
## Only the end of a log is read; a crash is always the last thing in it.
const LOG_TAIL_BYTES := 65536
## Vulkan drivers older than this on Windows laptops are years behind and a common cause of resets.
const OLD_VULKAN_MINOR := 3


static func mark_running(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join(MARKER_FILE), FileAccess.WRITE)
	if f != null:
		f.store_line(str(int(Time.get_unix_time_from_system())))


static func mark_clean(dir: String) -> void:
	var path := dir.path_join(MARKER_FILE)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## How the previous run ended. Clears the marker, so one crash is reported once.
static func take_last_crash(dir: String, log_dir: String = LOG_DIR) -> Kind:
	if not FileAccess.file_exists(dir.path_join(MARKER_FILE)):
		return Kind.NONE
	mark_clean(dir)
	return classify(_read_tail(previous_log(log_dir)))


static func classify(log_text: String) -> Kind:
	for mark: String in GPU_LOST_MARKS:
		if log_text.contains(mark):
			return Kind.GPU_LOST
	return Kind.CRASH if log_text.contains(CRASH_MARK) else Kind.NONE


## Godot renames the last run's godot.log to a timestamped name at startup; the newest one sorts last.
static func previous_log(log_dir: String) -> String:
	var newest := ""
	for file: String in DirAccess.get_files_at(log_dir):
		if file != LIVE_LOG and file.begins_with("godot") and file.ends_with(".log") and file > newest:
			newest = file
	return "" if newest == "" else log_dir.path_join(newest)


## A driver this old crashes on Safe graphics too, so it goes straight to the OpenGL renderer.
static func next_level(level: int, old_driver: bool = false) -> Level:
	if old_driver:
		return Level.COMPATIBILITY
	return clampi(level + 1, Level.SAFE, Level.COMPATIBILITY) as Level


## Writes (or removes) the startup override that selects the OpenGL renderer.
static func write_renderer(level: int, path: String = RENDERER_FILE) -> void:
	if level < Level.COMPATIBILITY:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("rendering", "renderer/rendering_method", COMPATIBILITY_METHOD)
	cfg.save(path)


## True when `level` asks for a renderer other than the one this run started with.
static func needs_restart(level: int, method: String) -> bool:
	return (level >= Level.COMPATIBILITY) != (method == COMPATIBILITY_METHOD)


## True for a Vulkan driver too old for 1.3 ("1.2.177" is a 2021 Intel driver).
static func is_old_driver(api_version: String, method: String) -> bool:
	if method == COMPATIBILITY_METHOD:
		return false
	var parts := api_version.split(".")
	return parts.size() >= 2 and int(parts[0]) == 1 and int(parts[1]) < OLD_VULKAN_MINOR


## What the menu says after a crash; "" when there is nothing to say.
static func message(kind: Kind, level: int, old_driver: bool) -> String:
	match kind:
		Kind.GPU_LOST:
			var text := "The graphics driver stopped responding last time. "
			if level >= Level.COMPATIBILITY:
				text += "Restart Landfall to use the compatibility renderer, the most stable option."
			else:
				text += "Safe graphics are now on. You can change this in Settings."
			if old_driver:
				text += " Your graphics driver is several years old, and updating it may prevent this."
			return text
		Kind.CRASH:
			return "Landfall closed unexpectedly last time. Your world was kept from its last save."
	return ""


static func _read_tail(path: String) -> String:
	if path == "":
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	f.seek(maxi(0, f.get_length() - LOG_TAIL_BYTES))
	return f.get_buffer(LOG_TAIL_BYTES).get_string_from_ascii()
