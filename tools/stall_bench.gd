extends Node
## Finds freezes from shaders compiled during play: steps the clock through a day, then uses the flashlight,
## a glow lamp, a storm and held items for the first time, and prints every frame slower than --limit ms.
##   godot --rendering-method gl_compatibility res://tools/stall_bench.tscn -- --quality=low
## Optional: --no-warm (skip ShaderWarmup), --limit=250, --fps (frame times by day and night too).

const SEED := 1234
const KEY := "local:bench"
const DAY_STEPS := 144
const SETTLE_FRAMES := 3
const FPS_FRAMES := 90
const HELD: PackedStringArray = ["water_pouch", "pickaxe", "build_tool", "ration_bar", "o2_tank", "stone"]

var _limit_ms := 250.0
var _quality := "low"
var _warm := true
var _fps := false
var _stalls := 0
var _stalled_ms := 0.0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--limit="):
			_limit_ms = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--quality="):
			_quality = arg.get_slice("=", 1)
		elif arg == "--no-warm":
			_warm = false
		elif arg == "--fps":
			_fps = true
	_run.call_deferred()


func _run() -> void:
	var session := Session.new()
	session.save_root = "user://bench_saves"
	add_child(session)
	if session.start_solo({"world_name": "stalls", "seed": SEED, "new": true},
			{"player_key": KEY, "display_name": "Surveyor"}) != OK:
		get_tree().quit(1)
		return
	var w := session.world
	w.survival.time_scale = 0.0
	w.creatures.ai_enabled = false
	w.time_service.paused = true
	w.environment.apply_graphics_preset(_quality)
	var p := w.get_local_player()
	p.set_physics_process(false)
	var pod := w.environment.get_poi("pod")
	var eye := pod + Vector3(6, 0, 12)
	eye.y = w.get_height(eye.x, eye.z) + 0.4
	p.teleport(eye)
	p.rotation.y = atan2(eye.x - pod.x, eye.z - pod.z)
	print("%s, %s, %s, %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method(),
		get_window().size, _quality])
	var began := Time.get_ticks_msec()
	if _warm:
		await ShaderWarmup.run(w)
	print("Warm-up: %d ms" % (Time.get_ticks_msec() - began))
	await _step("first frames")
	for i in DAY_STEPS + 1:
		w.time_service.set_time(fposmod(0.3 + float(i) / DAY_STEPS, 1.0))
		await _step("clock " + w.time_service.get_clock_string())
	w.time_service.set_time(0.95)
	await _step("night")
	p.flashlight_on = true
	await _step("flashlight")
	var at := eye.lerp(pod, 0.4)
	at.y = w.get_height(at.x, at.z)
	w.building.server_place("glow_lamp", Transform3D(Basis.IDENTITY, at), KEY)
	await _step("lamp and flashlight")
	p.flashlight_on = false
	await _step("lamp")
	w.time_service.set_time(0.45)
	await _step("lamp by day")
	w.time_service.server_set_storm(StormCycle.Phase.STORM, 600.0)
	for i in 30:
		await _step("storm")
	w.time_service.server_set_storm(StormCycle.Phase.CLEAR, 600.0)
	for item: String in HELD:
		var inventory := w.inventory.get_player_inventory(KEY)
		inventory.clear()
		inventory.add(item, 1)
		w.inventory.server_changed(inventory.inventory_id)
		for i in 4:
			await _step("holding " + item)
	print("Stalls over %d ms: %d, %.1f s in total" % [int(_limit_ms), _stalls, _stalled_ms / 1000.0])
	if _fps:
		for hour: float in [0.45, 0.74, 0.95]:
			w.time_service.set_time(hour)
			await _frame_time(w.time_service.get_clock_string())
	session.shutdown(false)
	session.queue_free()
	for i in 3:
		await get_tree().process_frame
	get_tree().quit()


func _step(what: String) -> void:
	for i in SETTLE_FRAMES:
		var began := Time.get_ticks_usec()
		await get_tree().process_frame
		var ms := (Time.get_ticks_usec() - began) / 1000.0
		if ms >= _limit_ms:
			_stalls += 1
			_stalled_ms += ms
			print("  %s: %d ms" % [what, int(ms)])


func _frame_time(label: String) -> void:
	for i in 20:
		await get_tree().process_frame
	var ms: Array[float] = []
	for i in FPS_FRAMES:
		var began := Time.get_ticks_usec()
		await get_tree().process_frame
		ms.append((Time.get_ticks_usec() - began) / 1000.0)
	ms.sort()
	print("%s: median %.1f ms (%.0f fps), %d draw calls, %d primitives" % [label, ms[ms.size() / 2],
		1000.0 / ms[ms.size() / 2], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
