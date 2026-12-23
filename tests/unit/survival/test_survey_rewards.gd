extends NetTest

const HOST := "local:host"
const CLIENT := "local:client"


func test_field_upgrades_are_personal_replicated_and_derived_after_reload() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	var sv := w.survival
	sv.time_scale = 0.0
	var cfg := sv.config
	var base := sv.get_max_oxygen(CLIENT)
	var sites := w.environment.get_landmarks()
	assert_eq(sites.size(), 6)
	for i in sites.size():
		var id := "survey_" + sites[i]
		w.story.server_grant_log(CLIENT, id)
		w.story.server_grant_log(CLIENT, id)
		assert_eq(w.story.survey_count(CLIENT), i + 1)
		var bonus := cfg.reserve_capacity + (cfg.deep_reserve_capacity if i == 5 else 0.0)
		assert_eq(sv.get_max_oxygen(CLIENT), base + bonus)
		if i == 1 or i == 2:
			var before := float(sv.get_stats(CLIENT).thirst)
			sv.server_tick(1.0)
			var saving := cfg.recycler_saving if i == 2 else 0.0
			assert_almost_eq(before - float(sv.get_stats(CLIENT).thirst), cfg.thirst_drain_per_s() * (1.0 - saving), 0.001)
	sv.server_flush()
	assert_true(await eventually(func() -> bool: return client.world.story.survey_count(CLIENT) == 6))
	assert_true(await eventually(func() -> bool:
		return client.world.survival.get_local_stats().max_oxygen == sv.get_max_oxygen(CLIENT)))
	assert_eq(sv.get_max_oxygen(HOST), base)
	var saved := JSON.parse_string(JSON.stringify(w.story.serialize())) as Dictionary
	w.story.deserialize({})
	assert_eq(sv.get_max_oxygen(CLIENT), base)
	w.story.deserialize(saved)
	assert_eq(sv.get_max_oxygen(CLIENT), base + cfg.reserve_capacity + cfg.deep_reserve_capacity)
