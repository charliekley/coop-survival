extends "res://tools/capture_gameplay.gd"

const NODES: Array[String] = ["quartz_outcrop", "spore_shroom", "lumen_cap_patch", "sulfur_crust", "titanium_seam",
		"magmatite_vein", "lithium_salt_crust", "umbral_vein", "tender_relic_node"]
const RAW: Array[String] = ["quartz", "spore_sac", "lumen_cap", "sulfur", "titanium_ore", "magmatite", "lithium_salt",
		"umbral_ore", "chitin_shard", "stalker_gland", "tender_relic"]


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	_out_dir = str(_args.get("out", "/tmp"))
	var skip := str(_args.get("skip", "")).split(",")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var session := Session.new()
	session.name = "Session"
	session.save_root = "user://screenshot_saves_raw"
	add_child(session)
	session.start_solo({"world_name": "raw_shots", "new": true, "seed": 1234}, {"player_key": PLAYER_KEY, "display_name": "Survivor"})
	_ui = (load(App.GAME_UI_SCENE) as PackedScene).instantiate()
	add_child(_ui)
	_ui.call("bind_session", session)
	await _frames(30)
	_world = session.world
	_world.survival.time_scale = 0.0
	_world.creatures.ai_enabled = false
	_world.time_service.paused = true
	_world.time_service.set_time(0.45)
	var player := _world.get_local_player()
	player.input_locked = true
	var env := _world.environment
	print("VENT FIELDS ", env.get_vent_fields())
	var fields := env.get_vent_fields()
	if not fields.is_empty():
		var c := fields[0]
		await _look(player, c + Vector3(18, 0, 10), c, -0.2)
		await _shot("vent_field")
		var v := env.get_vent_sites()[0]
		await _look(player, v + Vector3(2.5, 0, 1.0), v + Vector3(-6, 0, -3), -0.25)
		_world.survival.server_tick(0.0)
		_world.survival.server_flush()
		if not skip.has("vent_heat_hud"):
			await _shot("vent_heat_hud")
		_world.time_service.set_time(0.8)
		await _look(player, c + Vector3(18, 0, 10), c, -0.2)
		await _shot("vent_field_dusk")
		_world.time_service.set_time(0.45)
	var g := _world.gathering
	for def_id: String in NODES:
		if skip.has(def_id):
			continue
		var found := -1
		for id: int in g.get_node_ids():
			if g.get_node_def(id).id == def_id:
				found = id
				break
		if found < 0:
			print("NO NODE ", def_id)
			continue
		var p := g.get_node_position(found)
		var dir := (Vector3(p.x, 0, p.z) - Vector3(env.get_poi("crash_site").x, 0, env.get_poi("crash_site").z)).normalized()
		if def_id == "titanium_seam":
			var gx := _world.get_height(p.x + 1.0, p.z) - _world.get_height(p.x - 1.0, p.z)
			var gz := _world.get_height(p.x, p.z + 1.0) - _world.get_height(p.x, p.z - 1.0)
			dir = Vector3(gx, 0, gz).normalized()
		await _look(player, p - dir * 3.2, p, -0.4)
		await _shot("node_" + def_id)
		if def_id == "lumen_cap_patch":
			_world.time_service.set_time(0.95)
			await _shot("node_lumen_cap_patch_night")
			_world.time_service.set_time(0.45)
		if def_id == "lithium_salt_crust":
			await _look(player, p - dir * 9.0 + Vector3(0, 0, 4), p, -0.25)
			await _shot("barrens_lithium")
	var inv := _world.inventory.get_player_inventory(PLAYER_KEY)
	for id: String in RAW:
		_world.inventory.server_give(PLAYER_KEY, id, 5)
	_ui.call("open_screen", "inventory")
	await _shot("pda_raw_items")
	_ui.call("close_screen")
	session.shutdown(false)
	get_tree().quit(0)


func _look(player: Player, eye: Vector3, target: Vector3, pitch: float) -> void:
	eye.y = _world.get_height(eye.x, eye.z) + 0.1
	player.teleport(eye)
	var dir := target - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	player.head.rotation.x = pitch
	player.head_pitch = pitch
	await _frames(SETTLE_FRAMES)
