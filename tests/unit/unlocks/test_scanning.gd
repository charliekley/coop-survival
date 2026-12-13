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
