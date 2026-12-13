extends NetTest
## Directive chain over the network: host-side events move a client's chain and the client sees it;
## shared steps count for teammates; late joiners and rejoiners get their state; it survives a save.

const HKEY := "local:host"
const CKEY := "local:client"
const LATE_KEY := "local:late"


func _current_id(s: Session, key: String) -> String:
	var d := s.world.story.directives.get_current(key)
	return d.id if d != null else ""


func test_client_sees_steps_completed_by_host_events() -> void:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	var csvc := client.world.story.directives
	assert_true(await eventually(func() -> bool: return csvc.has_record(CKEY)), "client got its record")
	assert_eq(_current_id(client, CKEY), "exit_pod")
	var flashes: Array[String] = []
	csvc.directive_completed.connect(func(_k: String, id: String) -> void: flashes.append(id))
	var hsvc := host.world.story.directives
	hsvc.server_complete(CKEY, "exit_pod")
	host.world.inventory.server_give(CKEY, "scanner", 1)
	host.world.unlocks.server_unlock(CKEY, "bp_fabricator")
	assert_eq(_current_id(host, CKEY), "salvage_materials", "unlock event moved the client's chain on the host")
	assert_eq(_current_id(host, HKEY), "exit_pod", "the host's own chain is separate")
	assert_true(await eventually(func() -> bool: return _current_id(client, CKEY) == "salvage_materials"),
		"client mirror follows")
	assert_true(flashes.has("scan_fabricator"), "client was told which step completed")
	host.world.inventory.server_give(CKEY, "plant_fiber", 3)
	assert_true(await eventually(func() -> bool:
		return csvc.get_progress(CKEY, csvc.get_current(CKEY)) == Vector2i(3, 7)), "progress replicated")


func test_shared_step_counts_for_teammates_and_late_joiners() -> void:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	var hsvc := host.world.story.directives
	for d: DirectiveDef in hsvc.chain:
		if d.id != "survey_signal":
			hsvc.server_complete(HKEY, d.id)
	host.world.story.server_grant_log(HKEY, "survey_monolith")
	assert_true(hsvc.is_chain_complete(HKEY))
	var csvc := client.world.story.directives
	assert_true(await eventually(func() -> bool: return csvc.is_done(CKEY, "survey_signal")),
		"teammate's survey counts for the client")
	assert_eq(_current_id(client, CKEY), "exit_pod", "the client's own steps are still theirs")
	var late := await join_client(host, LATE_KEY)
	var lsvc := late.world.story.directives
	assert_true(await eventually(func() -> bool: return lsvc.has_record(LATE_KEY)), "late joiner got its record")
	assert_eq(_current_id(late, LATE_KEY), "exit_pod")
	assert_true(lsvc.is_done(LATE_KEY, "survey_signal"), "late joiner sees the shared step done")
	assert_false(lsvc.is_done(LATE_KEY, "exit_pod"))


func test_progress_persists_and_rejoiners_get_it() -> void:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	var hsvc := host.world.story.directives
	hsvc.server_complete(CKEY, "exit_pod")
	host.world.inventory.server_give(CKEY, "scanner", 1)
	hsvc.server_complete(CKEY, "scan_fabricator")
	host.world.inventory.server_give(CKEY, "plant_fiber", 3)
	assert_true(host.world.inventory.server_take(InventoryService.player_inv_id(CKEY), {"plant_fiber": 3}))
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	client.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	assert_eq(_current_id(host2, CKEY), "salvage_materials", "loaded from the save")
	var client2 := await join_client(host2, CKEY)
	var csvc := client2.world.story.directives
	assert_true(await eventually(func() -> bool: return _current_id(client2, CKEY) == "salvage_materials"),
		"rejoining client gets its saved step")
	assert_eq(csvc.get_item_progress(CKEY, csvc.get_current(CKEY), "plant_fiber"), 3,
		"received-while-active counts survive the save")
	assert_eq(_current_id(client2, HKEY), "", "clients only mirror their own chain")
