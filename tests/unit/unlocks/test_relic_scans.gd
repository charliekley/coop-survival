extends NetTest
## Tender relic readouts: scanning a relic node (before picking it up) grants the Nth relic readout for
## the Nth distinct relic, unlocks the Tender mantle blueprint, reaches the client's PDA Discoveries and
## survives a save. Readouts are short scanner text (StoryService.RELIC_ARC).

const KEY := "local:host"
const CLIENT := "local:client"
const SCANNABLE := "tender_relic"


func _relic_ids(w: World) -> Array[int]:
	var out: Array[int] = []
	for id: int in w.gathering.get_node_ids():
		var def := w.gathering.get_node_def(id)
		if def != null and def.id == "tender_relic_node":
			out.append(id)
	return out


func test_readouts_are_scanner_text() -> void:
	var def := Content.get_scannable(SCANNABLE)
	assert_not_null(def)
	assert_eq(Content.get_resource_node("tender_relic_node").scannable_id, SCANNABLE, "relic nodes are scannable")
	assert_gte(def.log_sequence.size(), 3, "a few distinct readouts")
	assert_eq(StoryService.count_in_arc(StoryService.RELIC_ARC), def.log_sequence.size())
	var bodies: Dictionary = {}
	for id: String in def.log_sequence:
		var l := Content.get_log(id)
		assert_eq(l.arc, StoryService.RELIC_ARC)
		assert_eq(l.spawn_poi, "", "granted by scans, not placed")
		assert_ne(l.body, "")
		assert_false(bodies.has(l.body), "%s is distinct" % id)
		bodies[l.body] = true
		assert_false(l.body.contains("you two") or l.body.contains("both of you"), "any number of readers")


func test_each_distinct_relic_gives_the_next_readout() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	var seq := Content.get_scannable(SCANNABLE).log_sequence
	assert_false(w.unlocks.is_blueprint_unlocked(KEY, "bp_tender_mantle"))
	w.unlocks.server_register_scan(KEY, SCANNABLE, "node_a")
	assert_true(w.story.has_log(KEY, seq[0]))
	assert_false(w.story.has_log(KEY, seq[1]))
	assert_true(w.unlocks.is_blueprint_unlocked(KEY, "bp_tender_mantle"), "first relic unlocks the mantle")
	w.unlocks.server_register_scan(KEY, SCANNABLE, "node_a")
	assert_false(w.story.has_log(KEY, seq[1]), "the same relic twice gives nothing new")
	for i in range(1, seq.size()):
		w.unlocks.server_register_scan(KEY, SCANNABLE, "node_%d" % i)
		assert_true(w.story.has_log(KEY, seq[i]), "relic %d -> readout %d" % [i + 1, i + 1])
	var n := w.story.get_collected_logs(KEY).size()
	w.unlocks.server_register_scan(KEY, SCANNABLE, "node_extra")
	assert_eq(w.story.get_collected_logs(KEY).size(), n, "no readouts past the sequence")
	assert_eq(w.story.get_unread_logs(KEY, StoryService.RELIC_ARC).size(), seq.size())


func test_client_scans_a_relic_node_and_reads_it_in_the_pda() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT)
	var ids := _relic_ids(host.world)
	assert_gt(ids.size(), 0, "the world has relics")
	if ids.is_empty():
		return
	var inst := "node_%d" % ids[0]
	var seq := Content.get_scannable(SCANNABLE).log_sequence
	host.world.inventory.server_give(CLIENT, "scanner", 1)
	var spot := host.world.gathering.get_node_position(ids[0]) + Vector3.UP
	assert_eq(host.world.unlocks.check_scan(CLIENT, SCANNABLE, inst), "too far")
	assert_eq(host.world.unlocks.check_scan(CLIENT, "landmark_monolith", inst), "instance mismatch")
	client.world.get_local_player().teleport(spot)
	assert_true(await eventually(func() -> bool:
		return host.world.unlocks.check_scan(CLIENT, SCANNABLE, inst) == ""))
	client.world.unlocks.request_scan(SCANNABLE, inst)
	assert_true(await eventually(func() -> bool: return client.world.story.has_log(CLIENT, seq[0])), "client gets readout 1")
	assert_true(await eventually(func() -> bool:
		return client.world.unlocks.is_blueprint_unlocked(CLIENT, "bp_tender_mantle")), "client sees the blueprint")
	assert_false(host.world.story.has_log(KEY, seq[0]), "only the scanner's player")
	var panel := DiscoveriesPanel.new()
	add_child_autofree(panel)
	panel.setup(client.world)
	var entries := panel.get_entries()
	assert_eq(entries.size(), 1)
	assert_eq(entries[0].id, seq[0], "listed under Discoveries")
	assert_eq(panel.get_unread_count(), 1)


func test_relic_readouts_survive_a_save() -> void:
	var host := await start_host()
	var w := host.world
	var seq := Content.get_scannable(SCANNABLE).log_sequence
	w.unlocks.server_register_scan(CLIENT, SCANNABLE, "node_1")
	w.unlocks.server_register_scan(CLIENT, SCANNABLE, "node_2")
	assert_eq(w.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	assert_true(host2.world.story.has_log(CLIENT, seq[1]))
	assert_eq(host2.world.unlocks.get_scan_count(CLIENT, SCANNABLE), 2)
	host2.world.unlocks.server_register_scan(CLIENT, SCANNABLE, "node_3")
	assert_true(host2.world.story.has_log(CLIENT, seq[2]), "the sequence carries on after loading")
