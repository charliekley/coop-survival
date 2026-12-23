extends GutTest
## WorldAudio maps resource nodes to sounds and every mapped id exists in the sound library.


func test_gather_sound_mapping() -> void:
	assert_eq(WorldAudio.gather_sound_for(Content.get_resource_node("fiber_plant")), "gather_plant")
	assert_eq(WorldAudio.gather_sound_for(Content.get_resource_node("crash_debris")), "gather_metal")
	assert_eq(WorldAudio.gather_sound_for(Content.get_resource_node("copper_vein")), "gather_rock")


func test_all_hooked_sounds_exist() -> void:
	var lib := Sfx.get_library()
	for id: String in ["footstep_ground", "gather_plant", "gather_metal", "gather_rock", "item_pickup",
			"craft_done", "build_place", "build_remove", "scan_done", "player_hurt", "low_oxygen_beep"]:
		assert_not_null(lib.find(id), "sound %s exists" % id)


func test_drive_library_and_cues() -> void:
	for kind in ["press","air","rotor","relay"]:
		for phase in ["on","run","off"]:
			var sound := Sfx.get_library().find("drive_"+kind+"_"+phase)
			assert_not_null(sound)
			if sound != null:
				assert_eq(sound.loop,phase=="run")
				assert_gt(sound.stream.get_length(),0.5)
	assert_not_null(Sfx.get_library().find("drive_fault"))
	assert_eq(WorldAudio.cue(-1,1,"air"),"")
	assert_eq(WorldAudio.cue(0,1,"air"),"drive_air_on")
	assert_eq(WorldAudio.cue(1,0,"air"),"drive_air_off")
	assert_eq(WorldAudio.cue(1,2,"air"),"drive_fault")
	assert_eq(WorldAudio.cue(2,2,"air"),"")


func test_no_drone_on_an_idle_grid() -> void:
	var m := Machine.new()
	m.machine_def = Content.get_machine("smelter")
	m.powered = true
	assert_eq(WorldAudio.drive_state(m),WorldAudio.Drive.IDLE)
	m.demand_now = 20.0
	assert_eq(WorldAudio.drive_state(m),WorldAudio.Drive.RUN)
	m.powered = false
	assert_eq(WorldAudio.drive_state(m),WorldAudio.Drive.FAULT)
	m.free()
