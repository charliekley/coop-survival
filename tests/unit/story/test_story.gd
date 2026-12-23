extends NetTest
## StoryService: pickups placed, collection validated and persisted.

const KEY := "local:host"
const PROBE_HEIGHT := 0.5
const WORLD_LAYER := 1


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
	assert_eq(inter.prompt, "Read Roll call")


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


func test_log_pickups_are_not_buried_in_geometry() -> void:
	var host := await start_host({}, KEY, true)
	await wait_physics_frames(3)
	var s := host.world.story
	var space := host.world.get_world_3d().direct_space_state
	# Control: the probe does hit solid geometry (the cave wall opposite its mouth).
	var env := host.world.environment
	var cave := env.get_poi("cave")
	var crash := env.get_poi("crash_site")
	var back := Vector3(cave.x - crash.x, 0, cave.z - crash.z).normalized() * env.config.cave_ring_radius
	var wall := PhysicsPointQueryParameters3D.new()
	wall.position = Vector3(cave.x + back.x, env.get_height(cave.x + back.x, cave.z + back.z) + 1.5, cave.z + back.z)
	wall.collision_mask = WORLD_LAYER
	assert_gt(space.intersect_point(wall).size(), 0, "probe sanity: the back wall of the cave is solid")
	for id: String in s.pickup_positions:
		var q := PhysicsPointQueryParameters3D.new()
		q.position = (s.pickup_positions[id] as Vector3) + Vector3.UP * PROBE_HEIGHT
		q.collision_mask = WORLD_LAYER
		var hits := space.intersect_point(q)
		var blockers: Array[String] = []
		for h: Dictionary in hits:
			var n := h["collider"] as Node
			if n != null and not str(n.get_path()).contains("LogPickups"):
				blockers.append(n.name)
		assert_eq(blockers, [] as Array[String], "%s pickup is clear" % id)


func test_trail_logs_lead_from_grove_to_cave() -> void:
	for id: String in ["log_trail_grove", "log_trail_ore", "log_trail_cave"]:
		var def := Content.get_log(id)
		assert_not_null(def, id)
		assert_eq(def.arc, "trail")
	assert_eq(Content.get_log("log_trail_cave").spawn_poi, "cave")


func test_survey_tracks_each_player_and_restores_fog() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var story := host.world.story
	var key := client.local_player_key()
	var far := Vector3(-230, 6, 220)
	assert_false(story.explored(key, far))
	story.survey_position(key, far)
	assert_true(await eventually(func() -> bool: return client.world.story.explored(key, far), 5.0))
	assert_false(story.explored(host.local_player_key(), far))
	var saved := JSON.parse_string(JSON.stringify(story.serialize())) as Dictionary
	story.deserialize({})
	assert_false(story.explored(key, far))
	story.deserialize(saved)
	assert_true(story.explored(key, far))
	assert_false(story.explored(key, -far))
