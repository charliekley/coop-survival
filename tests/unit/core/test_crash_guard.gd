extends GutTest
## CrashGuard: telling a lost graphics device from an ordinary exit, and what follows.

const DIR := "user://test_crash_guard"
const GPU_LOG := "ERROR: Vulkan device was lost. This could be due to a driver issue\nCrashHandlerException: signal 4"


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for file: String in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))


func after_all() -> void:
	before_each()
	DirAccess.remove_absolute(DIR)


func _log(file: String, text: String) -> void:
	var f := FileAccess.open(DIR.path_join(file), FileAccess.WRITE)
	f.store_string(text)


func test_lost_device_is_reported_once() -> void:
	_log("godot2026-12-01T10.00.00.log", "all fine")
	_log("godot2026-12-02T10.00.00.log", GPU_LOG)
	_log("godot.log", "this run")
	CrashGuard.mark_running(DIR)
	assert_eq(CrashGuard.take_last_crash(DIR, DIR), CrashGuard.Kind.GPU_LOST)
	assert_eq(CrashGuard.take_last_crash(DIR, DIR), CrashGuard.Kind.NONE, "the marker is consumed")


func test_clean_exit_and_editor_stop_change_nothing() -> void:
	_log("godot2026-12-02T10.00.00.log", GPU_LOG)
	CrashGuard.mark_running(DIR)
	CrashGuard.mark_clean(DIR)
	assert_eq(CrashGuard.take_last_crash(DIR, DIR), CrashGuard.Kind.NONE)
	_log("godot2026-12-03T10.00.00.log", "Session started")
	CrashGuard.mark_running(DIR)
	assert_eq(CrashGuard.take_last_crash(DIR, DIR), CrashGuard.Kind.NONE, "killed without a crash in the log")


func test_only_the_end_of_a_long_log_is_needed() -> void:
	_log("godot2026-12-02T10.00.00.log", "x".repeat(CrashGuard.LOG_TAIL_BYTES * 2) + GPU_LOG)
	CrashGuard.mark_running(DIR)
	assert_eq(CrashGuard.take_last_crash(DIR, DIR), CrashGuard.Kind.GPU_LOST)


func test_levels_rise_to_the_compatibility_renderer() -> void:
	assert_eq(CrashGuard.next_level(0), CrashGuard.Level.SAFE)
	assert_eq(CrashGuard.next_level(1), CrashGuard.Level.COMPATIBILITY)
	assert_eq(CrashGuard.next_level(2), CrashGuard.Level.COMPATIBILITY)
	assert_eq(CrashGuard.next_level(0, true), CrashGuard.Level.COMPATIBILITY, "old drivers skip Safe, which crashes too")
	var path := DIR.path_join("renderer.cfg")
	CrashGuard.write_renderer(CrashGuard.Level.COMPATIBILITY, path)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(path), OK)
	assert_eq(cfg.get_value("rendering", "renderer/rendering_method"), "gl_compatibility")
	CrashGuard.write_renderer(CrashGuard.Level.SAFE, path)
	assert_false(FileAccess.file_exists(path), "lower levels go back to the project's renderer")
	assert_eq(ProjectSettings.get_setting("application/config/project_settings_override"), CrashGuard.RENDERER_FILE)


func test_restart_and_old_driver_checks() -> void:
	assert_true(CrashGuard.needs_restart(2, "forward_plus"))
	assert_false(CrashGuard.needs_restart(2, "gl_compatibility"))
	assert_true(CrashGuard.needs_restart(0, "gl_compatibility"))
	assert_true(CrashGuard.is_old_driver("1.2.177", "forward_plus"))
	assert_false(CrashGuard.is_old_driver("1.4.318", "forward_plus"))
	assert_false(CrashGuard.is_old_driver("3.3", "gl_compatibility"))


func test_messages() -> void:
	assert_eq(CrashGuard.message(CrashGuard.Kind.NONE, 0, true), "")
	assert_string_contains(CrashGuard.message(CrashGuard.Kind.GPU_LOST, 1, true), "updating it")
	assert_string_contains(CrashGuard.message(CrashGuard.Kind.GPU_LOST, 2, false), "Restart")


func test_integrated_gpus_are_recognised_on_both_renderers() -> void:
	assert_true(GpuInfo.is_integrated(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, "anything"))
	assert_true(GpuInfo.is_integrated(RenderingDevice.DEVICE_TYPE_OTHER, "Intel(R) Iris(R) Plus Graphics"))
	assert_false(GpuInfo.is_integrated(RenderingDevice.DEVICE_TYPE_OTHER, "NVIDIA GeForce RTX 3060"))
	assert_false(GpuInfo.is_integrated(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU, "Radeon Graphics"))
