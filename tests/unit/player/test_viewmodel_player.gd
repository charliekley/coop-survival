extends NetTest
## The first-person hands on a real player: only the local player has them, they hold what the hotbar
## selects (and follow the suit colour), and a swung tool's use lands when the strike does.


func _select(s: Session, item_id: String) -> Player:
	var me := s.world.get_local_player()
	var key := s.local_player_key()
	var inv: Inventory = s.world.inventory.get_inventory(InventoryService.player_inv_id(key))
	for i in InventoryService.HOTBAR_SLOTS:
		if str(inv.get_slot(i).get("id", "")) == item_id:
			me.select_slot(i)
			return me
	return me


func _give(host: Session, key: String, item_id: String) -> void:
	host.world.inventory.server_give(key, item_id, 1)


func test_only_the_local_player_has_hands() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var ckey := client_key(client)
	_give(host, ckey, "pickaxe")
	assert_true(await eventually(func() -> bool:
		var inv: Inventory = client.world.inventory.get_inventory(InventoryService.player_inv_id(ckey))
		return inv != null and inv.count_of("pickaxe") > 0), "client got the pickaxe")
	var me := _select(client, "pickaxe")
	await wait_process_frames(2)
	var vm := me.get_viewmodel()
	assert_not_null(vm, "local player has first-person hands")
	assert_true(vm.is_ancestor_of(me.get_held_model()), "held model is in the hands")
	assert_eq(vm.profile.id, "pickaxe")
	assert_true(vm.get_right_arm().get_grip().is_ancestor_of(me.get_held_model()), "gripped by the right fist")
	# Other players' copies of this player have no hands, only the avatar's held model.
	assert_true(await eventually(func() -> bool:
		var remote := host.world.players.get_player_by_key(ckey)
		return remote != null and remote.held_item_id == "pickaxe" and remote.get_held_model() != null), "host sees it")
	var remote := host.world.players.get_player_by_key(ckey)
	assert_null(remote.get_viewmodel(), "remote player has no viewmodel")
	assert_eq(remote.find_children("*", "Viewmodel", true, false).size(), 0)
	assert_not_null(host.world.get_local_player().get_viewmodel(), "the host has its own hands")


func test_hands_follow_suit_colour() -> void:
	var host := await start_host({}, "local:host", true)
	var me := host.world.get_local_player()
	host.world.inventory.server_give(host.local_player_key(), "scanner", 1)
	_select(host, "scanner")
	await wait_process_frames(2)
	host.world.players.request_suit_color("green")
	assert_true(await eventually(func() -> bool:
		return me.get_viewmodel().get_right_arm().get_accent() == SuitPalette.color("green")), "cuff turns green")


func test_flashlight_leaves_the_hands_to_their_own_light() -> void:
	var host := await start_host({}, "local:host", true)
	var me := host.world.get_local_player()
	host.world.inventory.server_give(host.local_player_key(), "pickaxe", 1)
	_select(host, "pickaxe")
	await wait_process_frames(2)
	var torch := me.get_node("Head/Flashlight") as SpotLight3D
	var fill := me.get_viewmodel().get_node("TorchFill") as OmniLight3D
	assert_false(fill.visible, "off with the flashlight")
	me.flashlight_on = true
	assert_true(torch.visible and fill.visible, "both come on")
	var meshes := me.get_viewmodel().find_children("*", "MeshInstance3D", true, false)
	assert_gt(meshes.size(), 0)
	for mi: MeshInstance3D in meshes:
		assert_eq(mi.layers & torch.light_cull_mask, 0, "%s is not in the beam" % mi.name)
		assert_ne(mi.layers & fill.light_cull_mask, 0, "%s gets the soft light" % mi.name)
	assert_eq(fill.light_cull_mask & 1, 0, "the soft light never touches the world")
	me.flashlight_on = false
	assert_false(fill.visible)


func test_pickaxe_hit_lands_with_the_strike() -> void:
	var host := await start_host({}, "local:host", true)
	var me := host.world.get_local_player()
	host.world.inventory.server_give(host.local_player_key(), "pickaxe", 1)
	_select(host, "pickaxe")
	await wait_process_frames(2)
	me.set_physics_process(false)
	var target := Interactable.new()
	add_child_autofree(target)
	var hits: Array[String] = []
	target.used.connect(func(_p: Player, id: String) -> void: hits.append(id))
	me._aim = target
	assert_true(me.use_primary(), "aimed use accepted")
	assert_true(me.has_pending_use())
	assert_eq(hits.size(), 0, "not yet: the pick is still winding up")
	var delay := me.get_viewmodel().profile.hit_delay()
	me._update_pending(delay * 0.5)
	assert_eq(hits.size(), 0)
	me._update_pending(delay)
	assert_eq(hits, ["pickaxe"] as Array[String], "the hit lands when the strike does")
	assert_false(me.has_pending_use())


func test_switches_reuse_prepared_models_and_evict_removed_items() -> void:
	var host := await start_host({}, "local:host", true)
	var key := host.local_player_key()
	for id: String in ["scanner", "pickaxe"]:
		_give(host, key, id)
	var p := _select(host, "scanner")
	await wait_process_frames(16)
	var scanner := p.get_held_model()
	assert_not_null(scanner)
	_select(host, "pickaxe")
	await wait_process_frames(2)
	assert_false(scanner.visible)
	_select(host, "scanner")
	await wait_process_frames(2)
	assert_same(p.get_held_model(), scanner)
	assert_true(scanner.visible)
	host.world.inventory.server_take(InventoryService.player_inv_id(key), {"scanner":1})
	await wait_process_frames(3)
	assert_null(p.get_held_model())
	assert_false(is_instance_valid(scanner))
