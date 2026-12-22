extends NetTest
## Emergency supply cases: opened once by anyone, contents to the opener, everyone sees the open lid, and
## neither reload nor a late join fills them again.

const KEY := "local:host"
const CLIENT := "local:client"
const CASE := "cache_hull"


func _case_id(g: GatherService) -> int:
	for id: int in g.get_node_ids():
		if g.get_node_def(id).id == CASE:
			return id
	return 0


func _visual(s: Session, id: int) -> CacheVisual:
	return s.world.gathering.get_node_visual(id).get_node("Visual") as CacheVisual


func test_models_are_cheap() -> void:
	for id: String in Content.resource_nodes:
		var def := Content.get_resource_node(id)
		if def.placement != CacheVisual.PLACEMENT:
			continue
		var v := CacheVisual.new(def)
		var meshes := v.find_children("*", "MeshInstance3D", true, false)
		assert_eq(meshes.size(), 2, "%s: case and lid" % id)
		assert_true(v.find_children("*", "Light3D", true, false).is_empty(), "no light")
		var tris := 0
		for m: MeshInstance3D in meshes:
			assert_eq(m.mesh.get_surface_count(), 1)
			tris += (m.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		assert_lt(tris, 2500, id)
		v.free()


func test_client_opens_a_case_once_and_everyone_sees_it() -> void:
	var host := await start_host()
	var client := await join_client(host, CLIENT)
	var g := host.world.gathering
	g.config.min_hit_interval_s = 0.0
	var id := _case_id(g)
	assert_gt(id, 0)
	var prompt := client.world.gathering.get_node_visual(id).get_node("Interactable") as NodeInteractable
	assert_string_contains(prompt.get_use_prompt(null, ""), "Open")
	client.world.gathering.request_hit(id, "")
	await wait_physics_frames(4)
	assert_true(g.is_node_alive(id), "not from across the map")
	client.world.players.get_local_player().global_position = g.get_node_position(id) + Vector3(1.2, 0.5, 0)
	await eventually(func() -> bool:
		return host.world.players.get_player_by_key(CLIENT).global_position.distance_to(g.get_node_position(id)) < 3.0)
	client.world.gathering.request_hit(id, "")
	client.world.gathering.request_hit(id, "")
	assert_true(await eventually(func() -> bool: return not client.world.gathering.is_node_alive(id)))
	var drops := g.get_node_def(id).drops
	for item: String in drops:
		assert_true(await eventually(func() -> bool:
			return client.world.inventory.get_local_inventory().count_of(item) == int(drops[item])), "%s once" % item)
	for s: Session in [host, client]:
		assert_true(_visual(s, id).is_open(), "lid up")
		assert_true(s.world.gathering.get_node_visual(id).visible, "the empty case stays")
	assert_true(prompt.is_refused(""))
	assert_string_contains(prompt.get_use_prompt(null, ""), "empty")
	g.server_tick(100000.0)
	assert_false(g.is_node_alive(id), "never refills")


func test_opened_case_stays_open_after_reload_and_for_late_joiners() -> void:
	var host := await start_host()
	var g := host.world.gathering
	var id := _case_id(g)
	assert_true(g.server_hit(KEY, id, ""))
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var again := await start_host({"new": false})
	assert_false(again.world.gathering.is_node_alive(id))
	assert_true(_visual(again, id).is_open())
	var late := await join_client(again, CLIENT)
	assert_true(await eventually(func() -> bool: return late.world.gathering.get_node_ids().size() > 0))
	assert_false(late.world.gathering.is_node_alive(id))
	assert_true(_visual(late, id).is_open())
