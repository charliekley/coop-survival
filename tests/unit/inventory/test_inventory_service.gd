extends NetTest
## Slot rules, equipment, split, quick-move, drop/pickup on a solo (listen-less) world.

const HOST_KEY := "local:host"


func _solo() -> Session:
	return await start_host({}, HOST_KEY, true)


func _inv(s: Session) -> Inventory:
	return s.world.inventory.get_player_inventory(HOST_KEY)


func _clear(s: Session) -> Inventory:
	var inv := _inv(s)
	inv.clear()
	return inv


func test_move_merge_and_swap() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var pid := InventoryService.player_inv_id(HOST_KEY)
	inv.set_slot(0, "stone", 10)
	inv.set_slot(1, "stone", 5)
	inv.set_slot(2, "plant_fiber", 3)
	assert_true(svc.server_move(pid, 0, pid, 1))
	assert_eq(inv.get_slot(1)["count"], 15)
	assert_true(inv.is_slot_empty(0))
	assert_true(svc.server_move(pid, 1, pid, 2), "different items swap")
	assert_eq(inv.get_slot(2)["id"], "stone")
	assert_eq(inv.get_slot(1)["id"], "plant_fiber")
	assert_false(svc.server_move(pid, 2, pid, 1, 1), "partial move onto another item rejected")
	assert_false(svc.server_move(pid, 5, pid, 6), "empty source")
	assert_false(svc.server_move(pid, 2, pid, 99), "bad slot")


func test_equip_rules() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var eq := svc.get_inventory(InventoryService.equip_inv_id(HOST_KEY))
	inv.set_slot(0, "pickaxe", 1)
	inv.set_slot(1, "o2_tank", 1)
	inv.set_slot(2, "hicap_o2_tank", 1)
	assert_false(svc.server_equip(HOST_KEY, 0), "pickaxe is not equippable")
	assert_true(svc.server_equip(HOST_KEY, 1))
	assert_eq(eq.get_slot(0)["id"], "o2_tank")
	assert_true(inv.is_slot_empty(1))
	assert_true(svc.server_equip(HOST_KEY, 2), "swap with the worn tank")
	assert_eq(eq.get_slot(0)["id"], "hicap_o2_tank")
	assert_eq(inv.get_slot(2)["id"], "o2_tank")
	assert_gt(svc.get_equipment_stat(HOST_KEY, "o2_capacity"), 0.0)
	# Direct move into an equipment slot must obey the slot type.
	var eid := InventoryService.equip_inv_id(HOST_KEY)
	var pid := InventoryService.player_inv_id(HOST_KEY)
	assert_false(svc.server_move(pid, 0, eid, 1), "pickaxe into suit slot rejected")
	assert_false(svc.server_move(pid, 2, eid, 1), "tank into suit slot rejected")
	assert_true(svc.server_unequip(HOST_KEY, 0))
	assert_true(eq.is_slot_empty(0))
	assert_eq(inv.count_of("hicap_o2_tank"), 1)


func test_unequip_needs_room() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var eq := svc.get_inventory(InventoryService.equip_inv_id(HOST_KEY))
	eq.set_slot(0, "o2_tank", 1)
	for i in inv.size():
		inv.set_slot(i, "pickaxe", 1)
	assert_false(svc.server_unequip(HOST_KEY, 0))
	assert_eq(eq.get_slot(0)["id"], "o2_tank")


func test_split_and_quick_move() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var pid := InventoryService.player_inv_id(HOST_KEY)
	inv.set_slot(0, "stone", 9)
	svc._srv_split(pid, 0)
	assert_eq(inv.get_slot(0)["count"], 5)
	assert_eq(inv.get_slot(1)["count"], 4)
	inv.set_slot(2, "pickaxe", 1)
	svc._srv_split(pid, 2)
	assert_true(inv.is_slot_empty(3), "single items do not split")
	# Quick move into the open container, then back.
	var cid := "container:900"
	var box := svc.server_create_inventory(cid, 4)
	svc.server_set_viewer(cid, 1, true)
	svc._srv_quick_move(pid, 0)
	assert_eq(box.count_of("stone"), 5)
	assert_true(inv.is_slot_empty(0))
	svc._srv_quick_move(cid, 0)
	assert_eq(inv.count_of("stone"), 9)
	assert_true(box.is_empty())
	# With no container open a tank is equipped.
	svc.server_set_viewer(cid, 1, false)
	inv.set_slot(5, "o2_tank", 1)
	svc._srv_quick_move(pid, 5)
	assert_eq(svc.get_inventory(InventoryService.equip_inv_id(HOST_KEY)).get_slot(0)["id"], "o2_tank")


func test_container_reach_uses_locator() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var cid := "container:901"
	svc.server_create_inventory(cid, 4)
	var player := s.world.players.get_player_by_key(HOST_KEY)
	player.global_position = Vector3(0, 0, 0)
	var spot := [Vector3(1, 0, 1)]
	svc.register_container_locator("container:", func(_id: String) -> Vector3: return spot[0])
	svc._srv_open(cid, true)
	assert_true((svc.viewers.get(cid, []) as Array).has(1), "in reach")
	svc.server_set_viewer(cid, 1, false)
	spot[0] = Vector3(100, 0, 0)
	svc._srv_open(cid, true)
	assert_false((svc.viewers.get(cid, []) as Array).has(1), "out of reach")
	spot[0] = Vector3.INF
	svc._srv_open(cid, true)
	assert_true((svc.viewers.get(cid, []) as Array).has(1), "unknown position skips the check")


func test_drop_and_pickup() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var pid := InventoryService.player_inv_id(HOST_KEY)
	inv.set_slot(3, "stone", 8)
	svc._srv_drop(pid, 3, 5)
	assert_eq(inv.get_slot(3)["count"], 3)
	var ids := svc.get_pickup_ids()
	assert_eq(ids.size(), 1)
	var info := svc.get_pickup_info(ids[0])
	assert_eq(info["item"], "stone")
	assert_eq(info["count"], 5)
	svc._srv_pickup(ids[0])
	assert_eq(inv.count_of("stone"), 8)
	await wait_physics_frames(2)
	assert_eq(svc.get_pickup_ids().size(), 0, "pickup despawned")


func test_pickup_partial_when_full() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	for i in inv.size():
		inv.set_slot(i, "stone", 50)
	inv.set_slot(0, "stone", 48)
	var def := Content.get_item("stone")
	var pos := s.world.players.get_player_by_key(HOST_KEY).global_position
	svc.server_spawn_pickup("stone", 5, pos)
	svc._srv_pickup(svc.get_pickup_ids()[0])
	assert_eq(inv.get_slot(0)["count"], def.max_stack if def.max_stack < 50 else 50)
	await wait_physics_frames(2)
	var ids := svc.get_pickup_ids()
	assert_eq(ids.size(), 1, "remainder stays on the ground")


func test_overflow_drops_pickup() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	for i in inv.size():
		inv.set_slot(i, "pickaxe", 1)
	assert_eq(svc.server_give(HOST_KEY, "stone", 4), 0, "overflow handled")
	assert_eq(svc.get_pickup_ids().size(), 1)
	assert_eq(svc.server_give(HOST_KEY, "stone", 4, false), 4, "no overflow drop when disabled by the caller")
	svc.drop_overflow = false
	assert_eq(svc.server_give(HOST_KEY, "stone", 4), 4)


func test_pickups_are_saved() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	svc.server_spawn_pickup("copper_ore", 7, Vector3(3, 1, 2))
	var data := svc.serialize()
	assert_eq((data["pickups"] as Array).size(), 1)
	var again: Dictionary = JSON.parse_string(JSON.stringify(data))
	svc.deserialize(again)
	await wait_physics_frames(2)
	var ids := svc.get_pickup_ids()
	assert_eq(ids.size(), 1)
	assert_eq(svc.get_pickup_info(ids[0])["count"], 7)
	assert_eq(svc.get_pickup_info(ids[0])["pos"], Vector3(3, 1, 2))


func test_take_all_and_deposit_matching() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var cid := "container:902"
	var box := svc.server_create_inventory(cid, 8)
	# Not viewing the container: refused.
	box.add("stone", 5)
	assert_eq(svc.server_transfer_all(HOST_KEY, 1, cid, "take_all"), 0, "must have it open")
	svc.server_set_viewer(cid, 1, true)
	box.add("plant_fiber", 3)
	assert_eq(svc.server_transfer_all(HOST_KEY, 1, cid, "take_all"), 8)
	assert_true(box.is_empty())
	assert_eq(inv.count_of("stone"), 5)
	# Deposit matching: only items the box already has, never from the hotbar.
	inv.clear()
	inv.set_slot(0, "stone", 4)          # hotbar: stays
	inv.set_slot(10, "stone", 6)         # backpack: goes
	inv.set_slot(11, "scrap_metal", 2)   # not in the box: stays
	box.add("stone", 1)
	assert_eq(svc.server_transfer_all(HOST_KEY, 1, cid, "deposit"), 6)
	assert_eq(box.count_of("stone"), 7)
	assert_eq(inv.get_slot(0)["count"], 4, "hotbar untouched")
	assert_eq(inv.count_of("scrap_metal"), 2, "unmatched item stays")
	assert_eq(svc.server_transfer_all(HOST_KEY, 1, InventoryService.player_inv_id(HOST_KEY), "take_all"), 0, "own backpack is not a container")


func test_client_take_all_over_network() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var key := client_key(client)
	var svc := host.world.inventory
	var cid := "container:903"
	var box := svc.server_create_inventory(cid, 4)
	box.add("resin", 3)
	client.world.inventory.request_open(cid)
	await wait_physics_frames(3)
	client.world.inventory.request_transfer_all(cid, "take_all")
	var ok := await eventually(func() -> bool:
		var mine := client.world.inventory.get_local_inventory()
		return mine != null and mine.count_of("resin") == 3, 5.0)
	assert_true(ok, "client backpack mirror got the items")
	assert_true(box.is_empty())
	assert_eq(svc.get_player_inventory(key).count_of("resin"), 3)


func test_client_is_told_when_overflow_drops() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var key := client_key(client)
	var inv := host.world.inventory.get_player_inventory(key)
	for i in inv.size():
		inv.set_slot(i, "pickaxe", 1)
	var got: Array = []
	client.world.inventory.items_overflowed.connect(func(k: String, item: String, n: int) -> void: got.append([k, item, n]))
	assert_eq(host.world.inventory.server_give(key, "stone", 4), 0)
	var ok := await eventually(func() -> bool: return not got.is_empty(), 5.0)
	assert_true(ok, "client heard about the dropped overflow")
	if ok:
		assert_eq(got[0], [key, "stone", 4])


func test_sort_backpack_and_container() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	inv.set_slot(0, "stone", 4)            # hotbar: stays put
	inv.set_slot(12, "stone", 3)
	inv.set_slot(9, "stone", 2)
	inv.set_slot(15, "pickaxe", 1)
	assert_true(svc.server_sort(1, InventoryService.player_inv_id(HOST_KEY)))
	assert_eq(inv.get_slot(0)["count"], 4, "hotbar untouched")
	var first := inv.get_slot(svc.hotbar_slots)
	assert_eq(first, {"id": "stone", "count": 5}, "merged, resources before tools")
	assert_eq(inv.get_slot(svc.hotbar_slots + 1)["id"], "pickaxe")
	var cid := "container:903"
	var box := svc.server_create_inventory(cid, 4)
	box.set_slot(3, "stone", 1)
	assert_false(svc.server_sort(1, cid), "must have it open")
	svc.server_set_viewer(cid, 1, true)
	assert_true(svc.server_sort(1, cid))
	assert_eq(box.get_slot(0), {"id": "stone", "count": 1})
	assert_false(svc.server_sort(1, InventoryService.equip_inv_id(HOST_KEY)), "equipment is never sorted")


func test_tools_go_to_the_hotbar_and_materials_to_the_backpack() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var hot := svc.hotbar_slots
	assert_eq(svc.server_give(HOST_KEY, "stone", 3), 0)
	assert_eq(inv.get_slot(hot).get("id", ""), "stone", "materials land in the first backpack slot")
	for i in hot:
		assert_true(inv.is_slot_empty(i), "hotbar left free")
	assert_eq(svc.server_give(HOST_KEY, "pickaxe", 1), 0)
	assert_eq(inv.get_slot(0).get("id", ""), "pickaxe", "tools land in the first hotbar slot")


func test_a_new_tool_moves_a_material_out_of_a_full_hotbar() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var hot := svc.hotbar_slots
	for i in hot:
		inv.set_slot(i, "pickaxe" if i < hot - 1 else "stone", 1 if i < hot - 1 else 7)
	assert_eq(svc.server_give(HOST_KEY, "survival_knife", 1), 0)
	assert_eq(inv.get_slot(hot - 1).get("id", ""), "survival_knife", "the tool takes the material's hotbar slot")
	assert_eq(inv.count_of("stone"), 7, "the material moved to the backpack, not lost")
	for i in hot:
		assert_ne(inv.get_slot(i).get("id", ""), "stone")


func test_a_tool_falls_back_to_the_backpack_when_the_hotbar_is_all_tools() -> void:
	var s := await _solo()
	var svc := s.world.inventory
	var inv := _clear(s)
	var hot := svc.hotbar_slots
	for i in hot:
		inv.set_slot(i, "pickaxe", 1)
	assert_eq(svc.server_give(HOST_KEY, "survival_knife", 1), 0)
	assert_eq(inv.get_slot(hot).get("id", ""), "survival_knife")


func test_legacy_three_slots_grow_and_equipped_module_survives_reload() -> void:
	var host := await _solo()
	var id := InventoryService.equip_inv_id(HOST_KEY)
	var gear := host.world.inventory.get_inventory(id)
	gear.resize(3)
	gear.set_slot(0,"o2_tank",1)
	assert_eq(host.world.save_service.save_now(),OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var second := await start_host({"new":false},HOST_KEY,true)
	gear = second.world.inventory.get_inventory(id)
	assert_eq(gear.size(),4)
	assert_eq(gear.get_slot(0).get("id"),"o2_tank")
	second.world.inventory.get_local_inventory().set_slot(4,"lens_mod",1)
	assert_true(second.world.inventory.server_equip(HOST_KEY,4))
	assert_eq(second.world.save_service.save_now(),OK)
	second.shutdown(false)
	await wait_physics_frames(5)
	var third := await start_host({"new":false},HOST_KEY,true)
	assert_eq(third.world.inventory.get_inventory(id).get_slot(3).get("id"),"lens_mod")
	assert_almost_eq(third.world.inventory.get_equipment_stat(HOST_KEY,"scan_reduction"),.35,.001)
