extends Node
## Repeatable outdoor load + first map open. Run with --disable-vsync res://tools/field_bench.tscn
## Optional user args: --samples=180 --shots=user://bench --quality=medium

const SEED := 1234
const WARMUP := 8
const KEY := "local:bench"
var _shots := ""
var _samples := 90
var _quality := "medium"


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_shots))
		elif arg.begins_with("--samples="):
			_samples = maxi(3, arg.get_slice("=", 1).to_int())
		elif arg.begins_with("--quality="):
			_quality = arg.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	var session := Session.new()
	session.save_root = "user://bench_saves"
	add_child(session)
	var then := Time.get_ticks_msec()
	var err := session.start_solo({"world_name":"bench", "seed":SEED, "new":true},
		{"player_key":KEY, "display_name":"Surveyor"})
	if err != OK:
		get_tree().quit(1)
		return
	print("World built in %d ms" % (Time.get_ticks_msec() - then))
	var w := session.world
	var ui := (load(App.GAME_UI_SCENE) as PackedScene).instantiate() as GameUI
	add_child(ui)
	ui.bind_session(session)
	w.survival.time_scale = 0.0
	w.creatures.ai_enabled = false
	w.time_service.paused = true
	w.time_service.set_time(0.43)
	w.environment.apply_graphics_preset(_quality)
	var p := w.get_local_player()
	p.set_physics_process(false)
	# Match the original camera foreground even after the starter kit changed.
	var inventory := w.inventory.get_player_inventory(KEY)
	inventory.clear()
	for item: String in ["scanner", "ration_bar", "water_pouch"]:
		inventory.add(item, 1 if item == "scanner" else 2)
	w.inventory.server_changed(inventory.inventory_id)
	p.input_locked = true
	var target := w.environment.get_poi("pod")
	var eye := target + Vector3(6, 0, 12)
	eye.y = w.get_height(eye.x, eye.z) + 0.4
	p.teleport(eye)
	p.rotation.y = atan2(eye.x - target.x, eye.z - target.z)
	print("Bench ", RenderingServer.get_video_adapter_name(), " ", get_window().size, " ", _quality)
	await _measure("pod")
	then = Time.get_ticks_msec()
	w.unlocks.server_unlock(KEY, "bp_fabricator")
	ui.open_screen("map")
	print("First map open %d ms" % (Time.get_ticks_msec() - then))
	await _shot("map")
	ui.close_screen()
	w.time_service.set_time(0.91)
	await _measure("night")
	ui.queue_free()
	session.shutdown(false)
	session.queue_free()
	for i in 3:
		await get_tree().process_frame
	get_tree().quit()


func _measure(label: String) -> void:
	for i in WARMUP:
		await get_tree().process_frame
	var ms: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in _samples:
		await get_tree().process_frame
		var t := Time.get_ticks_usec()
		ms.append((t - last) / 1000.0)
		last = t
	ms.sort()
	print("%s: %d frames, median %.2f ms, p95 %.2f ms, %d calls, %d primitives" % [
		label, ms.size(), ms[ms.size() / 2], ms[ceili(ms.size() * 0.95) - 1],
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	await _shot(label)


func _shot(label: String) -> void:
	if _shots.is_empty():
		return
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(label + ".png"))
