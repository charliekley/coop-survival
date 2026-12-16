extends Node
## Use --headless to isolate equip CPU work. A window also measures drawn frames.
const ITEMS: Array[String] = ["scanner", "pickaxe", "water_pouch", "build_tool", "ration_bar", "mining_drill", "o2_tank", "stone"]
const ROUNDS := 5


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var session := Session.new()
	session.headless_local_player = true
	session.save_root = "user://bench_saves"
	add_child(session)
	var key := "local:bench"
	if session.start_solo({"world_name":"equip", "seed":1234, "new":true}, {"player_key":key, "display_name":"Surveyor"}) != OK:
		get_tree().quit(1)
		return
	var w := session.world
	w.survival.time_scale = 0.0
	w.creatures.ai_enabled = false
	w.time_service.paused = true
	var p := w.get_local_player()
	p.input_locked = true
	p.set_physics_process(false)
	var inv := w.inventory.get_player_inventory(key)
	inv.clear()
	for id: String in ITEMS:
		inv.add(id, 1)
	w.inventory.server_changed(inv.inventory_id)
	var ui := (load(App.GAME_UI_SCENE) as PackedScene).instantiate() as GameUI
	add_child(ui)
	ui.bind_session(session)
	var cold := OS.get_cmdline_user_args().has("--cold")
	print("Slot warming frames ",0 if cold else 24)
	for i in (0 if cold else 24):
		await get_tree().process_frame
	var first: Array[float] = []
	var warm: Array[float] = []
	var frames: Array[float] = []
	for r in ROUNDS:
		for i in ITEMS.size():
			var slot := (i + 1) % ITEMS.size()
			var t := Time.get_ticks_usec()
			p.select_slot(slot)
			p._rebuild_held_mesh()
			var elapsed := (Time.get_ticks_usec() - t) / 1000.0
			await get_tree().process_frame
			var frame := (Time.get_ticks_usec() - t) / 1000.0
			if r == 0:
				first.append(elapsed)
				print("First rotation %s  %.3f ms CPU, %.2f ms frame" % [p.held_item_id, elapsed, frame])
			else:
				warm.append(elapsed)
				frames.append(frame)
	first.sort()
	print("First selections median %.3f ms, max %.3f ms" % [first[first.size()/2],first.back()])
	warm.sort()
	frames.sort()
	print("%d repeat switches  CPU median %.3f ms, p95 %.3f ms, max %.3f ms. Frame median %.2f ms, p95 %.2f ms." % [
		warm.size(), warm[warm.size()/2], warm[ceili(warm.size()*0.95)-1], warm.back(),
		frames[frames.size()/2], frames[ceili(frames.size()*0.95)-1]])
	ui.queue_free()
	session.shutdown(false)
	session.queue_free()
	for i in 3:
		await get_tree().process_frame
	get_tree().quit()
