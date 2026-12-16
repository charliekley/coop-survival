extends NetTest
## Landmark surveys: every landmark is scannable through its own bodies; the host validates distance,
## the scanner and the scan time; the readout (a survey log) reaches the scanning client, late joiners
## and the save, with unread markers.

const KEY := "local:host"
const CLIENT := "local:client"
const LATE := "local:late"
const LANDMARK := "monolith"
const SCANNABLE := "landmark_monolith"
const ENTRY := "survey_monolith"
## Pretend the scan began this long ago (ms) so the scan-time check passes without waiting.
const LONG_AGO_MS := 60000


func _age_scan_start(u: UnlockService, key: String) -> void:
	u._scan_starts[key]["msec"] = int(u._scan_starts[key]["msec"]) - LONG_AGO_MS


func test_every_landmark_has_a_survey_entry() -> void:
	var cfg := load("res://game/environment/environment_config.tres") as EnvironmentConfig
	for spec: LandmarkSpec in cfg.landmarks:
		var def := Content.get_scannable(ScanProps.LANDMARK_PREFIX + spec.id)
		assert_not_null(def, "%s is scannable" % spec.id)
		if def == null:
			continue
		var entry := Content.get_log(def.grants_log)
		assert_not_null(entry, "%s grants a readout" % spec.id)
		if entry != null:
			assert_eq(entry.arc, StoryService.SURVEY_ARC)
			assert_eq(entry.spawn_poi, "", "readouts are not pickups")
			assert_ne(entry.body, "")
	assert_eq(StoryService.count_in_arc(StoryService.SURVEY_ARC), cfg.landmarks.size(), "one entry per landmark")


func test_landmark_bodies_carry_a_scannable() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	var ids := w.environment.get_landmarks()
	assert_gt(ids.size(), 0)
	for id: String in ids:
		var key := ScanProps.LANDMARK_PREFIX + id
		var inst: Dictionary = w.unlocks.scannable_instances.get(key, {})
		assert_true(bool(inst.get("timed", false)), "%s registered as a timed scan" % id)
		assert_gt(float(inst.get("reach", 0.0)), w.unlocks.config.scan_reach, "big landmarks scan from further")
		var holder := w.environment.find_child(LandmarkBuilder.HOLDER_PREFIX + id, true, false)
		var bodies := holder.find_children("*", "StaticBody3D", true, false)
		assert_gt(bodies.size(), 0, "%s has a body" % id)
		for body: Node in bodies:
			var sc := Scannable.find_for(body)
			assert_true(sc != null and sc.instance_key == key, "%s body is scannable" % id)
			assert_true(Interactable.find_for(body) is ScanInteractable)


func test_host_validates_distance_scanner_and_time() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	var u := w.unlocks
	w.inventory.server_give(KEY, "scanner", 1)
	var p := w.players.get_local_player()
	p.global_position = Vector3(900, 0, 900)
	assert_eq(u.check_scan(KEY, SCANNABLE, SCANNABLE), "too far")
	p.global_position = w.environment.get_poi(LANDMARK)
	assert_eq(u.check_scan(KEY, SCANNABLE, SCANNABLE), "scan not started")
	u.request_scan_begin(SCANNABLE, SCANNABLE)
	assert_eq(u.check_scan(KEY, SCANNABLE, SCANNABLE), "too fast")
	u.request_scan(SCANNABLE, SCANNABLE)
	assert_false(w.story.has_log(KEY, ENTRY), "an instant scan is rejected")
	_age_scan_start(u, KEY)
	var inv := w.inventory.get_player_inventory(KEY)
	inv.remove("scanner", 1)
	assert_eq(u.check_scan(KEY, SCANNABLE, SCANNABLE), "no scanner")
	inv.add("scanner", 1)
	assert_eq(u.check_scan(KEY, SCANNABLE, SCANNABLE), "")
	u.request_scan(SCANNABLE, SCANNABLE)
	assert_true(w.story.has_log(KEY, ENTRY), "survey entry granted")
	assert_true(u.has_scanned_instance(KEY, SCANNABLE))
	assert_eq(w.story.get_unread_logs(KEY, StoryService.SURVEY_ARC), PackedStringArray([ENTRY]), "unread")
	w.story.request_mark_read(ENTRY)
	assert_true(w.story.is_log_read(KEY, ENTRY))
	assert_true(w.story.get_unread_logs(KEY).is_empty())


func test_scan_controller_reports_the_start() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.inventory.server_give(KEY, "scanner", 1)
	var p := w.players.get_local_player()
	p.global_position = w.environment.get_poi(LANDMARK)
	var ctl: ScanController = p.get_node("ScanController")
	var holder := w.environment.find_child(LandmarkBuilder.HOLDER_PREFIX + LANDMARK, true, false)
	var target := Scannable.find_for(holder.find_children("*", "StaticBody3D", true, false)[0])
	var scan_time := Content.get_scannable(SCANNABLE).scan_time
	ctl.step(scan_time * 0.5, true, target)
	assert_true(w.unlocks._scan_starts.has(KEY), "the scanner told the host it started")
	_age_scan_start(w.unlocks, KEY)
	ctl.step(scan_time * 0.6, true, target)
	assert_true(w.story.has_log(KEY, ENTRY), "a full scan through the controller is accepted")


func test_client_scans_landmark_and_sees_entry() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT)
	host.world.inventory.server_give(CLIENT, "scanner", 1)
	var spot := host.world.environment.get_poi(LANDMARK) + Vector3.UP
	client.world.players.get_local_player().global_position = spot
	var ok := await eventually(func() -> bool:
		var hp := host.world.players.get_player_by_key(CLIENT)
		return hp != null and hp.global_position.distance_to(spot) < 3.0, 5.0, "host sees the client at the landmark")
	assert_true(ok)
	var cu := client.world.unlocks
	cu.request_scan_begin(SCANNABLE, SCANNABLE)
	ok = await eventually(func() -> bool: return host.world.unlocks._scan_starts.has(CLIENT))
	assert_true(ok, "host recorded the scan start")
	cu.request_scan(SCANNABLE, SCANNABLE)
	await wait_physics_frames(10)
	assert_false(host.world.story.has_log(CLIENT, ENTRY), "too quick: rejected")
	_age_scan_start(host.world.unlocks, CLIENT)
	cu.request_scan(SCANNABLE, SCANNABLE)
	ok = await eventually(func() -> bool: return client.world.story.has_log(CLIENT, ENTRY))
	assert_true(ok, "client sees the survey entry")
	assert_true(cu.has_scanned_instance(CLIENT, SCANNABLE), "client mirror knows it is scanned")
	assert_false(host.world.story.has_log(KEY, ENTRY), "only the scanning player gets it")
	assert_eq(client.world.story.get_unread_logs(CLIENT, StoryService.SURVEY_ARC).size(), 1)
	client.world.story.request_mark_read(ENTRY)
	ok = await eventually(func() -> bool: return client.world.story.is_log_read(CLIENT, ENTRY))
	assert_true(ok, "read marker round-trips")
	assert_true(host.world.story.is_log_read(CLIENT, ENTRY))


func test_late_joiner_gets_their_entries_and_markers() -> void:
	var host := await start_host()
	var w := host.world
	w.unlocks.server_register_scan(LATE, SCANNABLE, SCANNABLE)
	w.unlocks.server_register_scan(LATE, "landmark_fossil", "landmark_fossil")
	w.story.read[LATE] = [ENTRY]
	var late := await join_client(host, LATE)
	var ok := await eventually(func() -> bool: return late.world.story.get_collected_logs(LATE).size() == 2)
	assert_true(ok, "late joiner receives their own entries")
	assert_true(late.world.story.is_log_read(LATE, ENTRY))
	assert_eq(late.world.story.get_unread_logs(LATE, StoryService.SURVEY_ARC), PackedStringArray(["survey_fossil"]))
	assert_true(late.world.unlocks.has_scanned_instance(LATE, SCANNABLE))


func test_entries_and_markers_survive_a_save() -> void:
	var host := await start_host()
	var w := host.world
	w.unlocks.server_register_scan(CLIENT, SCANNABLE, SCANNABLE)
	w.unlocks.server_register_scan(CLIENT, "landmark_glow_pool", "landmark_glow_pool")
	w.story.read[CLIENT] = [ENTRY]
	assert_eq(w.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var s2 := host2.world.story
	assert_true(s2.has_log(CLIENT, ENTRY))
	assert_true(s2.has_log(CLIENT, "survey_glow_pool"))
	assert_true(s2.is_log_read(CLIENT, ENTRY))
	assert_false(s2.is_log_read(CLIENT, "survey_glow_pool"))
	assert_true(host2.world.unlocks.has_scanned_instance(CLIENT, SCANNABLE))
	var client := await join_client(host2, CLIENT)
	var ok := await eventually(func() -> bool: return client.world.story.has_log(CLIENT, "survey_glow_pool"))
	assert_true(ok, "rejoining player gets them back")


func test_old_saves_count_collected_logs_as_read() -> void:
	var host := await start_host({}, KEY, true)
	var s := host.world.story
	s.deserialize({"logs": {KEY: ["log_nav_pull"]}})
	assert_true(s.is_log_read(KEY, "log_nav_pull"), "no read list = everything already seen")
	var data: Dictionary = JSON.parse_string(JSON.stringify({"logs": {KEY: ["log_nav_pull", ENTRY]}, "read": {KEY: ["log_nav_pull"]}}))
	s.deserialize(data)
	assert_false(s.is_log_read(KEY, ENTRY))
	assert_true(s.is_log_read(KEY, "log_nav_pull"))
