extends Node
## Run with an actual display and --rendering-method gl_compatibility.
## Compare the same seeded solo world after each shutdown, once caches are warm.

const CYCLES := 3
const SETTLE_FRAMES := 3


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A rendering display is required to measure texture memory.")
		get_tree().quit(2)
		return
	var baseline := 0
	for i in CYCLES:
		if not await _cycle():
			get_tree().quit(1)
			return
		var used := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		if i == 0:
			baseline = used
		print("Reload %d | texture bytes %d | change from first %+d" % [i + 1, used, used - baseline])
	get_tree().quit()


func _cycle() -> bool:
	var session := Session.new()
	session.save_root = "user://reload_audit"
	add_child(session)
	var err := session.start_solo({"world_name":"reload", "seed":1234, "new":true},
		{"player_key":"local:bench", "display_name":"Surveyor"})
	if err == OK:
		session.world.time_service.paused = true
		session.world.time_service.set_time(0.42)
		session.world.creatures.ai_enabled = false
		for i in SETTLE_FRAMES:
			await RenderingServer.frame_post_draw
	session.shutdown(false)
	session.queue_free()
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	return err == OK
