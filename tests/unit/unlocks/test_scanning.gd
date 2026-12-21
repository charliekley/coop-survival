extends NetTest
## Scanning: fragment counts, duplicates, server validation, ScanController progress, props.

const KEY := "local:host"


func _solo() -> Session:
	var host := await start_host({}, KEY, true)
	host.world.inventory.server_give(KEY, "scanner", 1)
	return host


func _move_to(host: Session, instance_key: String) -> void:
	var p := host.world.players.get_local_player()
	p.global_position = host.world.unlocks.scannable_instances[instance_key]["pos"]


func test_props_exist_and_registered() -> void:
	var host := await _solo()
	var root := host.world.get_node("ScanProps")
	assert_eq(root.get_child_count(), ScanProps.LAYOUT.size())
	var pod := host.world.environment.get_poi("pod")
	for entry: Dictionary in ScanProps.LAYOUT:
		var info: Dictionary = host.world.unlocks.scannable_instances[entry["key"]]
		assert_gt((info["pos"] as Vector3).distance_to(pod), 6.0, "%s away from pod" % entry["key"])


func test_two_distinct_tank_fragments_unlock() -> void:
	var host := await _solo()
	var u := host.world.unlocks
	assert_eq(u.server_register_scan(KEY, "tank_fragment", "crash_tank_0").size(), 0)
	assert_false(u.is_blueprint_unlocked(KEY, "bp_o2_tank"))
	assert_eq(u.server_register_scan(KEY, "tank_fragment", "crash_tank_0").size(), 0, "duplicate ignored")
	assert_eq(u.get_scan_count(KEY, "tank_fragment"), 1)
	assert_eq(u.server_register_scan(KEY, "tank_fragment", "crash_tank_1"), PackedStringArray(["bp_o2_tank"]))
	assert_true(u.is_blueprint_unlocked(KEY, "bp_o2_tank"))
	assert_true(u.is_recipe_unlocked(KEY, "o2_tank"))


func test_blueprint_status() -> void:
	var host := await _solo()
	var u := host.world.unlocks
	var st := u.get_blueprint_status(KEY, "bp_o2_tank")
	assert_false(st["unlocked"])
	assert_eq(st["progress"], [0, 2])
	assert_ne(st["hint"], "")
	u.server_register_scan(KEY, "tank_fragment", "crash_tank_0")
	assert_eq(u.get_blueprint_status(KEY, "bp_o2_tank")["progress"], [1, 2])
	u.server_register_scan(KEY, "tank_fragment", "crash_tank_2")
	var done := u.get_blueprint_status(KEY, "bp_o2_tank")
	assert_true(done["unlocked"])
	assert_eq(done["progress"], [2, 2])


func test_scan_request_distance_and_instance_validation() -> void:
	var host := await _solo()
	var u := host.world.unlocks
	var p := host.world.players.get_local_player()
	p.global_position = Vector3(500, 0, 500)
	assert_eq(u.check_scan(KEY, "crashed_fabricator", "crash_fabricator_0"), "too far")
	assert_eq(u.check_scan(KEY, "crashed_fabricator", "bogus"), "unknown instance")
	assert_eq(u.check_scan(KEY, "tank_fragment", "crash_fabricator_0"), "instance mismatch")
	assert_ne(u.check_scan(KEY, "mender_frond", "node_17"), "", "distant or mismatched resource")
	assert_eq(u.check_scan(KEY, "landmark_monolith", "node_999999"), "unknown instance")
	u.request_scan("crashed_fabricator", "crash_fabricator_0")
	assert_false(u.is_blueprint_unlocked(KEY, "bp_fabricator"), "far scan rejected")
	_move_to(host, "crash_fabricator_0")
	u.request_scan("crashed_fabricator", "crash_fabricator_0")
	assert_true(u.is_blueprint_unlocked(KEY, "bp_fabricator"))


func test_scan_controller_progress() -> void:
	var host := await _solo()
	var w := host.world
	var p := w.players.get_local_player()
	_move_to(host, "crash_fabricator_0")
	var ctl: ScanController = p.get_node("ScanController")
	assert_not_null(ctl, "controller created for local player")
	var target := w.get_node("ScanProps/crash_fabricator_0/Scannable") as Scannable
	var seen: Array[float] = []
	w.unlocks.scan_progress.connect(func(_id: String, f: float) -> void: seen.append(f))
	var scan_time := Content.get_scannable("crashed_fabricator").scan_time
	ctl.step(scan_time * 0.5, true, target)
	assert_almost_eq(seen[-1], 0.5, 0.01)
	ctl.step(0.08, true, null)
	assert_eq(seen[-1], 0.5, "a short aim slip pauses the scan")
	ctl.step(0.1 * scan_time, true, target)
	assert_almost_eq(seen[-1], 0.6, 0.01)
	ctl.step(0.5, true, null)
	assert_eq(seen[-1], -1.0)
	ctl.step(scan_time * 0.5, true, target)
	ctl.step(scan_time * 0.2, false, target)
	assert_eq(seen[-1], -1.0, "released resets")
	ctl.step(scan_time * 0.6, true, target)
	assert_almost_eq(seen[-1], 0.6, 0.01, "progress restarted")
	ctl.step(scan_time * 0.5, true, target)
	assert_true(w.unlocks.is_blueprint_unlocked(KEY, "bp_fabricator"), "completed scan unlocks")
	# Already scanned: no further progress.
	seen.clear()
	ctl.step(1.0, true, target)
	assert_true(seen.is_empty() or seen[-1] == -1.0)


func test_scan_grants_log() -> void:
	var host := await _solo()
	host.world.unlocks.server_register_scan(KEY, "alien_artifact", "artifact_0")
	assert_true(host.world.story.has_log(KEY, "log_artifact_echo"))
	assert_true(host.world.unlocks.is_blueprint_unlocked(KEY, "bp_alien_alloy"))


func test_wrecks_share_one_surface_per_design() -> void:
	for id in ["crashed_fabricator", "tank_fragment", "solar_array_wreck", "extractor_fragment"]:
		var a := ScanProps.build_prop(id, "a")
		var b := ScanProps.build_prop(id, "b")
		var mesh := (a.get_node("Salvage") as MeshInstance3D).mesh
		assert_eq(mesh.get_surface_count(), 1)
		assert_same(mesh, (b.get_node("Salvage") as MeshInstance3D).mesh)
		a.free()
		b.free()


func test_starter_scans_are_clear_on_approach() -> void:
	var host := await _solo()
	await wait_physics_frames(3)
	var world := host.world
	var space := world.get_world_3d().direct_space_state
	for entry: Dictionary in ScanProps.LAYOUT:
		if entry.poi != "crash_site":
			continue
		var prop := world.get_node("ScanProps/" + entry.key) as StaticBody3D
		var eye := prop.to_global(Vector3(0, 1.6, 3))
		var target := prop.to_global(Vector3(0, 0.65, 0))
		var ray := PhysicsRayQueryParameters3D.create(eye, target, 1 | ScanProps.LAYER_STRUCTURE | ScanProps.LAYER_INTERACTABLE)
		assert_same(space.intersect_ray(ray).get("collider"), prop, entry.key)


func test_living_scan_tracks_range_timing_and_counts_species_once() -> void:
	var host := await _solo()
	var w := host.world
	w.creatures.ai_enabled = false
	var u := w.unlocks
	var player := w.get_local_player()
	var id := w.creatures.server_spawn("lantern_grazer",player.global_position+Vector3.RIGHT*5)
	var animal := w.creatures.get_creature(id)
	var subject := Scannable.find_for(animal)
	assert_not_null(subject)
	if subject == null:
		return
	var target := subject.instance_key
	var bio := subject.scannable_id
	assert_eq(u.check_scan(KEY,bio,target),"scan not started")
	assert_eq(u.check_scan(KEY,"bio_stalker",target),"instance mismatch")
	u.request_scan_begin(bio,target)
	assert_eq(u.check_scan(KEY,bio,target),"too fast")
	u._scan_starts[KEY].msec -= 2000
	var at := animal.global_position
	animal.global_position += Vector3.RIGHT*30
	assert_eq(u.check_scan(KEY,bio,target),"too far")
	animal.global_position = at
	u.request_scan(bio,target)
	assert_eq(u.get_scan_count(KEY,bio),1)
	assert_true(u.has_scanned_instance(KEY,bio))
	u.server_register_scan(KEY,bio,"wild:99")
	assert_eq(u.get_scan_count(KEY,bio),1)
	animal.health = 0
	assert_true(u._scan_target(target).is_empty())


func test_scanner_ray_at_ten_metres_and_save_reload() -> void:
	var host := await _solo()
	var w := host.world
	w.creatures.ai_enabled = false
	var player := w.get_local_player()
	player.set_physics_process(false)
	player.global_position = Vector3(34,70,32)
	var inv := w.inventory.get_player_inventory(KEY)
	inv.set_slot(0,"scanner",1)
	inv.set_slot(1,"",0)
	player.select_slot(0)
	assert_eq(player.aim_ray.target_position.length(),14.0)
	var id := w.creatures.server_spawn("drifter",player.global_position)
	var animal := w.creatures.get_creature(id)
	animal.global_position = player.aim_ray.to_global(Vector3.FORWARD*10)
	await wait_physics_frames(3)
	player.aim_ray.force_raycast_update()
	player._update_aim()
	var ctl := player.get_node("ScanController") as ScanController
	var target := ctl._find_target()
	assert_not_null(target)
	if target==null:
		return
	ctl.advance(.3,true)
	w.unlocks._scan_starts[KEY].msec -= 2000
	ctl.advance(1.0,true)
	assert_eq(w.unlocks.get_scan_count(KEY,"bio_drifter"),1)
	player.select_slot(1)
	assert_eq(player.aim_ray.target_position.length(),6.0)
	assert_eq(w.save_service.save_now(),OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var restored := await start_host({"new":false},KEY,true)
	assert_eq(restored.world.unlocks.get_scan_count(KEY,"bio_drifter"),1)


func test_client_observation_is_personal_and_replicated() -> void:
	var host := await start_host()
	var w := host.world
	w.creatures.ai_enabled = false
	var client := await join_client(host)
	var key := client_key(client)
	var observer := w.players.get_player_by_key(key)
	w.inventory.server_give(key,"scanner",1)
	var id := w.creatures.server_spawn("lantern_grazer",observer.global_position+Vector3.RIGHT*5)
	var target := UnlockService.WILD_PREFIX+str(id)
	var bio := "bio_lantern_grazer"
	await eventually(func() -> bool: return client.world.creatures.get_creature(id)!=null)
	client.world.unlocks.request_scan_begin(bio,target)
	await eventually(func() -> bool: return w.unlocks._scan_starts.has(key))
	if not w.unlocks._scan_starts.has(key):
		return
	w.unlocks._scan_starts[key].msec -= 2000
	client.world.unlocks.request_scan(bio,target)
	await eventually(func() -> bool: return client.world.unlocks.get_scan_count(key,bio)==1)
	assert_eq(w.unlocks.get_scan_count(key,bio),1)
	assert_eq(w.unlocks.get_scan_count(w.local_player_key(),bio),0)


func test_prism_changes_scan_time_only_when_equipped() -> void:
	var host := await _solo()
	var w := host.world
	var target := w.get_node("ScanProps/crash_fabricator_0/Scannable") as Scannable
	_move_to(host,"crash_fabricator_0")
	var def := Content.get_scannable("crashed_fabricator")
	w.inventory.get_local_inventory().set_slot(8,"lens_mod",1)
	assert_eq(w.unlocks.scan_seconds(KEY,def),def.scan_time)
	assert_true(w.inventory.server_equip(KEY,8))
	assert_almost_eq(w.unlocks.scan_seconds(KEY,def),0.65*def.scan_time,0.001)
	var ctl: ScanController = w.get_local_player().get_node("ScanController")
	ctl.step(def.scan_time*0.66,true,target)
	assert_true(w.unlocks.is_blueprint_unlocked(KEY,"bp_fabricator"))
