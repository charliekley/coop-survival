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
