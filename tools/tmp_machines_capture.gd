extends "res://tools/capture_gameplay.gd"
## TEMP: renders of the base-building machines. Delete before committing.

const LAYOUT: Array = [
	["geothermal_tap", Vector3(0, 0, 0)], ["wind_turbine", Vector3(-5, 0, -4)], ["wind_turbine", Vector3(-8, 0, 1)],
	["power_cell_charger", Vector3(-3, 0, 3)], ["bioreactor", Vector3(4, 0, -1)], ["chem_lab", Vector3(7, 0, -1)],
	["arc_furnace", Vector3(10.5, 0, -1)], ["assembler", Vector3(4, 0, 4)], ["storage_crate", Vector3(6.5, 0, 4.5)],
	["transfer_link", Vector3(8.5, 0, 3)], ["auto_sorter", Vector3(11, 0, 4)], ["storage_crate", Vector3(13, 0, 6)],
	["storage_crate", Vector3(10, 0, 6.5)], ["smelter", Vector3(1, 0, 6)], ["solar_panel", Vector3(-3, 0, 7)],
]


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	_out_dir = str(_args.get("out", "/tmp"))
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var session := Session.new()
	session.name = "Session"
	session.save_root = "user://screenshot_saves_machines"
	add_child(session)
	session.start_solo({"world_name": "machine_shots", "new": true, "seed": 1234}, {"player_key": PLAYER_KEY, "display_name": "Survivor"})
	_ui = (load(App.GAME_UI_SCENE) as PackedScene).instantiate()
	add_child(_ui)
	_ui.call("bind_session", session)
	await _frames(30)
	_world = session.world
	_world.survival.time_scale = 0.0
	_world.creatures.ai_enabled = false
	_world.time_service.paused = true
	_world.time_service.set_time(0.42)
	_world.power.vent_provider = func(_p: Vector3, _r: float) -> bool: return true
	for bp: String in ["bp_survival_basics", "bp_power", "bp_automation", "bp_fabricator", "bp_chemistry", "bp_metallurgy", "bp_geothermal", "bp_logistics"]:
		_world.unlocks.server_unlock(PLAYER_KEY, bp)
	for item: Array in [["build_tool", 1], ["metal_plate", 12], ["glass", 6], ["titanium_plate", 8], ["circuit_board", 4], ["copper_wire", 8], ["polymer", 3], ["stone", 20]]:
		_world.inventory.server_give(PLAYER_KEY, str(item[0]), int(item[1]))
	var base := _world.environment.get_poi("crash_site") + Vector3(-28, 0, 18)
	var ids: Dictionary = {}
	for e: Array in LAYOUT:
		var id := _place(str(e[0]), base + (e[1] as Vector3), 0.0)
		ids[str(e[0]) + str(e[1])] = id
	var m := func(piece: String) -> Machine:
		for k: String in ids:
			if k.begins_with(piece):
				return _world.power.get_machine(int(ids[k]))
		return null
	var inv := _world.inventory
	inv.get_inventory((m.call("bioreactor") as Machine).get_input_inventory_id()).add("plant_fiber", 20)
	inv.get_inventory((m.call("chem_lab") as Machine).get_input_inventory_id()).add("sulfur", 10)
	inv.get_inventory((m.call("chem_lab") as Machine).get_input_inventory_id()).add("filtered_water", 5)
	inv.get_inventory((m.call("arc_furnace") as Machine).get_input_inventory_id()).add("titanium_ore", 20)
	inv.get_inventory((m.call("power_cell_charger") as Machine).get_input_inventory_id()).add("power_cell_empty", 3)
	var asm := m.call("assembler") as AssemblerMachine
	asm.server_configure(PLAYER_KEY, {"recipe": "metal_plate"})
	inv.get_inventory((m.call("storage_crate") as Machine).get_input_inventory_id()).add("scrap_metal", 30)
	var sorter := m.call("auto_sorter") as SorterMachine
	var crates := sorter.get_crates()
	if crates.size() >= 2:
		sorter.server_configure(PLAYER_KEY, {"rules": [{"crate": crates[0].entity_id, "filter": "metal_plate"}, {"crate": crates[1].entity_id, "filter": "*"}]})
	_world.power.auto_tick = false
	PowerTestHelper.advance(_world, 6.0, 0.5)
	var player := _world.get_local_player()
	player.input_locked = true
	var focus := base + Vector3(3, 0, 2)
	var eye := base + Vector3(2, 0, 17)
	eye.y = _world.get_height(eye.x, eye.z) + 3.0
	player.teleport(eye)
	var dir := focus - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	_world.power.auto_tick = true
	await _frames(SETTLE_FRAMES)
	await _shot("m1_base_day")
	eye = base + Vector3(9, 0, 9)
	eye.y = _world.get_height(eye.x, eye.z) + 1.4
	player.teleport(eye)
	dir = base + Vector3(7, 0, 0) - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	await _frames(SETTLE_FRAMES)
	await _shot("m2_processors")
	eye = base + Vector3(-1, 0, 8)
	eye.y = _world.get_height(eye.x, eye.z) + 1.6
	player.teleport(eye)
	dir = base + Vector3(-4, 0, -1) - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	await _frames(SETTLE_FRAMES)
	await _shot("m3_power")
	_world.time_service.set_time(0.83)
	eye = base + Vector3(4, 0, 15)
	eye.y = _world.get_height(eye.x, eye.z) + 2.0
	player.teleport(eye)
	dir = focus - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	await _frames(SETTLE_FRAMES)
	await _shot("m4_base_dusk")
	_ui.call("open_screen", "build_menu")
	await _shot("m5_build_menu")
	_world.request_ui("machine", {"entity_id": asm.entity_id})
	await _shot("m6_assembler_ui")
	_world.request_ui("machine", {"entity_id": sorter.entity_id})
	await _shot("m7_sorter_ui")
	_ui.call("open_screen", "crafting", {"station": "hand"})
	await _frames(5)
	await _shot("m8_crafting_book")
	session.shutdown(false)
	get_tree().quit(0)
