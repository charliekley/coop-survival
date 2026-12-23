extends NetTest
## The optional stories: found spots, the knocking, the clamps, rewards, saving and late joiners.

const KEY := "local:host"


func _host(solo := true) -> Session:
	var host := await start_host({}, KEY, solo)
	host.world.creatures.ai_enabled = false
	host.world.story.traces.server_place()
	return host


func _stand_at(s: Session, key: String, id: String) -> void:
	var p := s.world.players.get_player_by_key(key)
	p.global_position = SideStoriesView.target_position(s.world.story.traces, id) + Vector3(0, 0, 1.0)


## A client moves its own player; the host has to see it there.
func _walk_to(host: Session, client: Session, key: String, id: String) -> void:
	_stand_at(client, key, id)
	client.world.players.get_player_by_key(key).set_physics_process(false)
	var at := SideStoriesView.target_position(host.world.story.traces, id)
	await eventually(func() -> bool: return host.world.players.get_player_by_key(key).global_position.distance_to(at) < 2.0, 5.0)


func _knock(s: Session, n: int) -> void:
	var t := s.world.story.traces
	for i in n:
		t.request_use("door")
	t._physics_process(t.config.knock_pause_s + 0.1)


## Moves the world clock so that the last beat passed the case `seconds` ago.
func _set_since_beat(s: Session, seconds: float) -> void:
	var t := s.world.story.traces
	s.world.time_service.paused = true
	var env := s.world.environment
	env.set_process(false)
	env._clock += seconds - t.since_beat()
	if env._clock < 0.0:
		env._clock += env.heartbeat_config.period_s


func test_spots_are_free_and_kept() -> void:
	var host := await _host()
	var w := host.world
	var t := w.story.traces
	assert_eq(t.sites.size(), SideStories.SITES.size())
	var others := StorySites.obstacles(w, Vector3.ZERO, 2000.0, [] as Array[Vector3])
	for id: String in t.sites:
		var at := t.sites[id].origin
		for c: Vector3 in others:
			assert_gt(Vector2(c.x - at.x, c.y - at.z).length(), c.z + SideStories.SITES[id] - 0.01, id)
		assert_ne(w.building._protected_space("storage_crate", Transform3D(Basis(), at)), "", id)


func test_reading_the_monolith_lights_the_way() -> void:
	var host := await _host()
	var t := host.world.story.traces
	t.server_poll()
	assert_false(t.carrier)
	host.world.story.server_grant_log(KEY, SideStories.CARRIER_LOG)
	t.server_poll()
	assert_true(t.carrier)
	assert_true(bool(t.serialize()["carrier"]))


func test_the_host_places_one_site_at_a_time() -> void:
	var host := await start_host({}, KEY, true)
	var t := host.world.story.traces
	t.set_physics_process(false)
	t.sites.clear()
	t._turn = 0
	for i in SideStories.SITES.size():
		t.server_poll()
		assert_eq(t.sites.size(), i + 1)
	assert_true(host.world.has_node("Traces/Sites/HideShell"))


func test_nothing_lands_on_wrecks_or_boulders() -> void:
	var host := await _host()
	var env := host.world.environment
	var circles := StorySites.scan_circles(env)
	for i in ScanProps.LAYOUT.size():
		var id := str(ScanProps.LAYOUT[i]["id"])
		if not VehicleWreck.has(id):
			continue
		assert_gt(circles[i].z, float(VehicleWreck.MODELS[id]["size"].z) * 0.5, "the whole wreck")
		var at := Vector3(circles[i].x, env.get_height(circles[i].x, circles[i].y), circles[i].y)
		assert_true(StorySites.is_blocked(host.world, at.x, at.z, 1.0, 0.0), "%s is solid" % id)
		var spot := StorySites.settle(host.world, at, Vector2(0, 40), 3.0, 1, [] as Array[Vector3])
		assert_gt(Vector2(spot.x - at.x, spot.z - at.z).length(), circles[i].z + 2.9, id)


func test_only_two_knocks_open_the_hide() -> void:
	var host := await _host()
	var t := host.world.story.traces
	_knock(host, 2)
	assert_false(t.hide_open, "too far away")
	_stand_at(host, KEY, "door")
	for wrong: int in [1, 3, 5]:
		_knock(host, wrong)
		assert_false(t.hide_open, "%d knocks" % wrong)
	t.request_use("keepsake")
	assert_true(t.taken.is_empty())
	_knock(host, 2)
	assert_true(t.hide_open)
	var use := host.world.get_node("Traces/Sites").find_child("Use_door", true, false) as StaticBody3D
	assert_eq(use.collision_layer, 0, "nothing in the open doorway")
	_stand_at(host, KEY, "keepsake")
	t.request_use("keepsake")
	t.request_use("keepsake")
	assert_eq(host.world.inventory.get_player_inventory(KEY).count_of(t.config.keepsake), 1, "one each")


func test_the_braid_hides_from_stalkers() -> void:
	var host := await _host()
	var w := host.world
	var before := float(w.creatures.get_player_snapshots()[0]["sight"])
	w.inventory.get_inventory("equip:" + KEY).set_slot(InventoryService.EQUIP_SLOTS.find("module"), "hush_mod", 1)
	var worn := float(w.creatures.get_player_snapshots()[0]["sight"])
	assert_almost_eq(worn, before * 0.65, 0.01)


func test_case_opens_only_while_a_beat_passes() -> void:
	var host := await _host()
	var w := host.world
	var t := w.story.traces
	_stand_at(host, KEY, "case")
	_set_since_beat(host, 20.0)
	assert_false(t.clamps_open())
	t.request_use("case")
	assert_false(t.case_open)
	_set_since_beat(host, 2.0)
	assert_true(t.clamps_open())
	assert_false(w.story.explored(KEY, w.environment.get_poi("cave")))
	var inv := w.inventory.get_player_inventory(KEY)
	var had := inv.count_of("titanium_ingot")
	t.request_use("case")
	assert_true(t.case_open)
	assert_eq(inv.count_of("titanium_ingot"), had + int(t.config.case_contents["titanium_ingot"]))
	assert_true(w.story.explored(KEY, w.environment.get_poi("cave")), "his chart")
	t.request_use("case")
	assert_eq(inv.count_of("titanium_ingot"), had + int(t.config.case_contents["titanium_ingot"]), "once")


func test_clamps_hang_open_when_the_beat_has_stopped() -> void:
	var host := await _host()
	_set_since_beat(host, 20.0)
	host.world.environment.heart_silent = true
	_stand_at(host, KEY, "case")
	host.world.story.traces.request_use("case")
	assert_true(host.world.story.traces.case_open)


func test_saves_and_saves_from_before() -> void:
	var host := await _host()
	var story := host.world.story
	var t := story.traces
	_stand_at(host, KEY, "door")
	_knock(host, 2)
	t.request_use("keepsake")
	var hide := t.sites["hide"]
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story.serialize()))
	story.deserialize({})
	assert_eq([t.sites.size(), t.hide_open, t.taken.size()], [0, false, 0], "a save from before")
	t.server_place()
	assert_eq(t.sites.size(), SideStories.SITES.size(), "old worlds get them too")
	story.deserialize(saved)
	assert_true(t.hide_open)
	assert_almost_eq(t.sites["hide"].origin, hide.origin, Vector3.ONE * 0.01)
	assert_eq(t.taken, [KEY] as Array[String])
	story.deserialize({StoryService.SAVE_TRACES: {"sites": {"hide": "x", "nope": [1, 2, 3, 4]}, "taken": 5}})
	assert_eq([t.sites.size(), t.taken.size()], [0, 0], "nonsense is ignored")


func test_client_and_late_joiner() -> void:
	var host := await _host(false)
	var client := await join_client(host)
	var key := client_key(client)
	var t := host.world.story.traces
	assert_true(await eventually(func() -> bool: return client.world.story.traces.sites.size() == t.sites.size(), 5.0))
	await _walk_to(host, client, key, "door")
	client.world.story.traces.request_use("door")
	client.world.story.traces.request_use("door")
	assert_true(await eventually(func() -> bool: return client.world.story.traces.hide_open, 5.0), "the client's two knocks")
	await _walk_to(host, client, key, "keepsake")
	client.world.story.traces.request_use("keepsake")
	assert_true(await eventually(func() -> bool: return client.world.story.traces.taken.has(key), 5.0))
	_set_since_beat(host, 1.0)
	_stand_at(host, KEY, "case")
	t.request_use("case")
	var cave := host.world.environment.get_poi("cave")
	assert_true(await eventually(func() -> bool: return client.world.story.explored(key, cave), 5.0))
	host.world.story.server_grant_log(key, SideStories.CARRIER_LOG)
	t.server_poll()
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return late.world.story.traces.case_open and late.world.story.explored("local:late", cave), 5.0))
	var there := late.world.story.traces
	assert_true(there.hide_open)
	assert_true(there.carrier)
	assert_false(there.taken.has("local:late"), "one is still waiting for them")
	var door := late.world.get_node("Traces/Sites/HideDoor") as Node3D
	assert_gt(door.position.distance_to(there.sites["hide"] * SideStoriesView.DOOR_AT), 1.5, "already open")
