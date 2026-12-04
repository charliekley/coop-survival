extends NetTest
## StoryService: pickups placed, collection validated and persisted.

const KEY := "local:host"


func test_pickups_placed_for_spawn_poi_logs() -> void:
	var host := await start_host({}, KEY, true)
	var s := host.world.story
	var expected := 0
	for id: String in Content.logs:
		if (Content.logs[id] as DataLogDef).spawn_poi != "":
			expected += 1
			assert_true(s.pickup_positions.has(id))
	assert_gt(expected, 1)
	assert_eq(host.world.get_node("LogPickups").get_child_count(), expected)
	var inter := host.world.get_node("LogPickups/Log_log_captain_final/Interactable") as Interactable
	assert_eq(inter.prompt, "Read Captain's Log: Final Entry")


func test_collect_requires_proximity() -> void:
	var host := await start_host({}, KEY, true)
	var s := host.world.story
	var p := host.world.players.get_local_player()
	p.global_position = Vector3(400, 0, 400)
	s.request_collect_log("log_captain_final")
	assert_false(s.has_log(KEY, "log_captain_final"))
	s.request_collect_log("log_artifact_echo")  # has no pickup
	assert_false(s.has_log(KEY, "log_artifact_echo"))
	p.global_position = s.pickup_positions["log_captain_final"]
	s.request_collect_log("log_captain_final")
	assert_true(s.has_log(KEY, "log_captain_final"))
	s.request_collect_log("log_captain_final")
	assert_eq(s.get_collected_logs(KEY).size(), 1, "idempotent")


func test_serialize_roundtrip() -> void:
	var host := await start_host({}, KEY, true)
	var s := host.world.story
	s.server_grant_log(KEY, "log_nav_pull")
	var data: Dictionary = JSON.parse_string(JSON.stringify(s.serialize()))
	s.collected.clear()
	s.deserialize(data)
	assert_true(s.has_log(KEY, "log_nav_pull"))
