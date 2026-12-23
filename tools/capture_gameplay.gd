extends Node
## Renders in-game screenshots WITH the HUD/UI into docs/screenshots/ (a solo world with a small base,
## a powered machine chain and a few open screens). Same requirements as capture_screenshots:
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . res://tools/capture_gameplay.tscn -- --size=1600x900
## Options: --out=res://docs/screenshots  --seed=N  --size=WxH

const PLAYER_KEY := "local:screenshot"
const SETTLE_FRAMES := 45
const HUT_OFFSET := Vector3(3, 0, -8)       # hut position relative to the copper vein
const FOCUS_OFFSET := Vector3(6, 0, -3)     # camera target relative to the copper vein
const CAMERA_OFFSET := Vector3(-3, 0, 12)   # camera position relative to the target
const HELD_SLOT := 3        # pickaxe
const TETHER_DIRECTION := Vector3(-1, 0, 0.6)
const TETHER_COUNT := 5
const TETHER_SPACING := 0.8   # fraction of the link range between tethers
const TETHER_TIME := 0.8      # dusk, so the glow shows
const AFT_EYE := Vector3(10, 1.0, 20)        # camera relative to the aft section POI
const AFT_LOOK := Vector3(0, 0, -4)
const AFT_TIME := 0.7
const AFT_CRAWLER := Vector3(5, 0, 10)
const ARRAY_OFFSET := Vector3(-4, 0, 8)   # signal array (already transmitted) relative to the aft POI

var _args: Dictionary = {}
var _out_dir: String = ""
var _world: World
var _ui: Node


func _ready() -> void:
	_args = _parse(OS.get_cmdline_user_args())
	_run.call_deferred()


func _parse(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for a: String in args:
		var kv := a.trim_prefix("--")
		var eq := kv.find("=")
		out[kv.substr(0, eq) if eq >= 0 else kv] = kv.substr(eq + 1) if eq >= 0 else "true"
	return out


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var size_parts := str(_args.get("size", "1600x900")).split("x")
	get_window().size = Vector2i(int(size_parts[0]), int(size_parts[1]))
	_out_dir = str(_args.get("out", "res://docs/screenshots"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	var session := Session.new()
	session.name = "Session"
	session.save_root = "user://screenshot_saves"
	add_child(session)
	var err := session.start_solo({"world_name": "gameplay_shots", "new": true, "seed": int(_args.get("seed", "1234"))},
		{"player_key": PLAYER_KEY, "display_name": "Survivor"})
	if err != OK:
		printerr("could not start session")
		get_tree().quit(1)
		return
	_ui = (load(App.GAME_UI_SCENE) as PackedScene).instantiate()
	add_child(_ui)
	_ui.call("bind_session", session)
	await _frames(30)
	_world = session.world
	_world.survival.time_scale = 0.0
	_world.creatures.ai_enabled = false
	_world.time_service.paused = true
	_world.time_service.set_time(0.45)
	_stock_player()
	var focus := _build_base(_world.environment.get_poi("crash_site"))
	_world.power.auto_tick = false
	PowerTestHelper.advance(_world, 120.0, 0.5)
	var player := _world.get_local_player()
	player.input_locked = true
	# Stand back so the base and the machine chain are both in view.
	var eye := focus + CAMERA_OFFSET
	eye.y = _world.get_height(eye.x, eye.z) + 1.0
	player.teleport(eye)
	var dir := focus - eye
	player.rotation.y = atan2(-dir.x, -dir.z)
	player.selected_slot = HELD_SLOT
	player.selected_slot_changed.emit(HELD_SLOT)
	await _frames(SETTLE_FRAMES)
	await _shot("game_base_hud")
	_ui.call("open_screen", "inventory")
	await _shot("game_inventory")
	_ui.call("open_screen", "crafting", {"station": "hand"})
	await _shot("game_crafting")
	_ui.call("open_screen", "research")
	await _shot("game_research")
	_ui.call("open_screen", "map")
	await _shot("game_map")
	_ui.call("close_screen")
	await _tether_shot(player)
	await _aft_shot(player)
	_place_transmitted_array(_world.environment.get_poi("aft_section") + ARRAY_OFFSET)
	await _frames(SETTLE_FRAMES)
	_ui.call("close_screen")
	_world.time_service.set_time(0.9)
	player.flashlight_on = true
	await _frames(SETTLE_FRAMES)
	await _shot("game_base_night")
	session.shutdown(false)
	get_tree().quit(0)


## A chain of oxygen tethers leading away from the escape pod, seen at dusk from beside the pod.
func _tether_shot(player: Player) -> void:
	var pod := _world.environment.get_poi("pod")
	var dir := TETHER_DIRECTION.normalized()
	var step := _world.building.config.tether_link_range * TETHER_SPACING
	for i in range(1, TETHER_COUNT + 1):
		_place("o2_tether", pod + dir * step * float(i) + dir.cross(Vector3.UP) * sin(float(i)) * 2.0)
	var eye := pod + dir * 3.0 - dir.cross(Vector3.UP) * 4.0
	eye.y = _world.get_height(eye.x, eye.z) + 1.0
	player.teleport(eye)
	var look := pod + dir * step * 2.5 - eye
	player.rotation.y = atan2(-look.x, -look.z)
	_world.time_service.set_time(TETHER_TIME)
	await _frames(SETTLE_FRAMES)
	await _shot("game_tethers")


func _aft_shot(player: Player) -> void:
	var aft := _world.environment.get_poi("aft_section")
	var eye := aft + AFT_EYE
	eye.y = _world.get_height(eye.x, eye.z) + AFT_EYE.y
	player.teleport(eye)
	var look := aft + AFT_LOOK - eye
	player.rotation.y = atan2(-look.x, -look.z)
	_world.time_service.set_time(AFT_TIME)
	_world.creatures.ai_enabled = false
	_world.creatures.server_spawn("wreck_crawler", aft + AFT_CRAWLER)
	await _frames(SETTLE_FRAMES)
	await _shot("game_aft_section")
	_world.time_service.server_set_storm(StormCycle.Phase.STORM)
	await _frames(SETTLE_FRAMES)
	await _shot("game_storm")
	_world.time_service.server_set_storm(StormCycle.Phase.CLEAR)
	_world.creatures.ai_enabled = false   # keep the crawler from chewing on the camera


func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, shot_name]
	img.save_png(ProjectSettings.globalize_path(path))
	print("saved ", path)


func _stock_player() -> void:
	for bp: String in ["bp_survival_basics", "bp_o2_tank", "bp_power", "bp_automation", "bp_fabricator"]:
		_world.unlocks.server_unlock(PLAYER_KEY, bp)
	for item: Array in [["scanner", 1], ["pickaxe", 1], ["build_tool", 1], ["plant_fiber", 14], ["scrap_metal", 22],
			["stone", 30], ["copper_ore", 8], ["metal_plate", 6], ["rope", 3], ["water_bulb", 3]]:
		if Content.get_item(str(item[0])) != null:
			_world.inventory.server_give(PLAYER_KEY, str(item[0]), int(item[1]))


func _place(piece_id: String, pos: Vector3, yaw: float = 0.0) -> int:
	var xform := Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, _world.get_height(pos.x, pos.z), pos.z))
	xform = _world.building.snap_transform(piece_id, xform)
	var id := _world.building.server_place(piece_id, xform, PLAYER_KEY)
	if id == 0:
		printerr("could not place ", piece_id, " at ", pos)
	return id


func _place_transmitted_array(pos: Vector3) -> void:
	var xform := Transform3D(Basis(), Vector3(pos.x, _world.get_height(pos.x, pos.z), pos.z))
	_world.building.server_place("signal_array", xform, PLAYER_KEY, {"progress": 1.0})


## Finds the copper vein nearest the crash site and builds a solar-powered extractor -> smelter -> storage
## chain on it, plus a small walled hut beside it. Returns the point the camera should look at.
func _build_base(near: Vector3) -> Vector3:
	var vein_id := 0
	var best := INF
	for id: int in _world.gathering.get_node_ids():
		var def := _world.gathering.get_node_def(id)
		if def != null and def.id == "copper_vein":
			var d := _world.gathering.get_node_position(id).distance_to(near)
			if d < best:
				best = d
				vein_id = id
	var m := near if vein_id == 0 else _world.gathering.get_node_position(vein_id)
	_place("auto_extractor", m + Vector3(3, 0, 0))
	_place("smelter", m + Vector3(6.5, 0, 0))
	_place("storage_crate", m + Vector3(9.5, 0, 0))
	_place("solar_panel", m + Vector3(6.5, 0, 3.5))
	_place("battery", m + Vector3(9.5, 0, 3.5))
	var hut := m + HUT_OFFSET
	_place("foundation", hut)
	_place("foundation", hut + Vector3(4, 0, 0))
	_place("wall", hut + Vector3(-2, 0, 0), PI * 0.5)
	_place("wall", hut + Vector3(0, 0, -2))
	_place("window_wall", hut + Vector3(4, 0, -2))
	_place("door_wall", hut + Vector3(6, 0, 0), PI * 0.5)
	_place("glow_lamp", hut + Vector3(2, 0, 4))
	_place("beacon", hut + Vector3(-4, 0, 3))
	_place("sleeping_cot", hut + Vector3(9, 0, -1))
	return m + FOCUS_OFFSET
