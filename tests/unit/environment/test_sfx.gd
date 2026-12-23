extends GutTest
## Sound table covers every id other systems rely on and points at real, non-empty streams.

const REQUIRED_IDS: Array[String] = [
	"footstep_ground", "gather_plant", "gather_rock", "gather_metal", "item_pickup", "craft_done",
	"build_place", "build_remove", "scan_loop", "scan_done", "ui_click", "creature_grazer",
	"creature_predator_growl", "creature_hit", "player_hurt", "low_oxygen_beep", "machine_hum", "door",
	"ambient_day", "ambient_night", "thruster_loop", "storm_wind",
]


func test_library_has_all_ids_with_streams() -> void:
	var lib := Sfx.get_library()
	assert_not_null(lib, "library loads")
	for id in REQUIRED_IDS:
		var def := lib.find(id)
		assert_not_null(def, "sound %s defined" % id)
		if def != null:
			assert_not_null(def.stream, "%s has a stream" % id)
			assert_gt(def.stream.get_length(), 0.0, "%s not empty" % id)


func test_loop_flags() -> void:
	var lib := Sfx.get_library()
	for id in ["scan_loop", "machine_hum", "ambient_day", "ambient_night", "thruster_loop", "storm_wind"]:
		assert_true(lib.find(id).loop, "%s loops" % id)
	assert_false(lib.find("footstep_ground").loop)


func test_make_looping_sets_loop_points() -> void:
	var def := Sfx.get_library().find("machine_hum")
	var looped := Sfx.make_looping(def.stream) as AudioStreamWAV
	assert_eq(looped.loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_gt(looped.loop_end, 0)


func test_play_is_a_safe_noop_headless() -> void:
	var n := Node3D.new()
	add_child_autofree(n)
	if Sfx.is_available():
		# Running with a display (e.g. from the editor's GUT panel): sounds really play.
		var p := Sfx.play_ui(n, "ui_click")
		assert_not_null(p, "plays with a display")
		Sfx.stop(p)
		return
	assert_null(Sfx.play_3d(n, "gather_rock", Vector3.ZERO))
	assert_null(Sfx.play_ui(n, "ui_click"))
	assert_null(Sfx.play_3d(n, "does_not_exist", Vector3.ZERO))


func test_ui_buttons_click() -> void:
	assert_not_null(Sfx.get_library().find(UiStyle.CLICK_SOUND), "click sound exists")
	var b := UiStyle.button("Hi")
	add_child_autofree(b)
	var fired := [false]
	b.pressed.connect(func() -> void: fired[0] = true)
	b.pressed.emit()
	assert_true(fired[0], "the click doesn't get in the way of the button's own handler")


func test_which_machines_hum() -> void:
	for id: String in ["smelter", "oxygenator", "auto_extractor", "biomass_generator"]:
		assert_true(Machine.wants_hum(Content.get_machine(id)), "%s hums while powered" % id)
	for id: String in ["solar_panel", "power_pole", "battery", "storage_crate"]:
		assert_false(Machine.wants_hum(Content.get_machine(id)), "%s is silent" % id)


func test_material_steps() -> void:
	for row in [["ground","meadow",false,"leaves"],["ground","grove",false,"leaves"],
			["ground","badlands",false,"sand"],["ground","barrens",false,"stone"],
			["metal","grove",false,"metal"],["metal","grove",true,"cabin"]]:
		for i in 2:
			var id := WorldAudio.step_sound(row[0],row[1],row[2],i)
			assert_eq(id,"footstep_"+str(row[3])+str(i))
			var sound := Sfx.get_library().find(id)
			assert_not_null(sound)
			if sound != null:
				assert_gt(sound.stream.get_length(),0.2)
				assert_false(sound.loop)
	assert_eq(WorldAudio.step_sound("ground","",false,0),"footstep_ground")
