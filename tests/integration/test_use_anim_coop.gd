extends NetTest
## Other players see tool use: the owner's swing / hold state reaches the host and other clients,
## only when it fits the held item, and a late joiner starts idle.

const OTHER_KEY: String = "local:other"


func _give_and_select(s: Session, key: String, item_id: String) -> void:
	var host_session: Session = sessions[0]
	host_session.world.inventory.server_give(key, item_id, 1)
	var inv: Inventory = s.world.inventory.get_inventory(InventoryService.player_inv_id(key))
	assert_true(await eventually(func() -> bool:
		for i in InventoryService.HOTBAR_SLOTS:
			if str(inv.get_slot(i).get("id", "")) == item_id:
				return true
		return false), "client got %s" % item_id)
	for i in InventoryService.HOTBAR_SLOTS:
		if str(inv.get_slot(i).get("id", "")) == item_id:
			var me := s.world.get_local_player()
			me.selected_slot = i
			me.selected_slot_changed.emit(i)
			return


func _shown(s: Session, key: String) -> String:
	var p := s.world.players.get_player_by_key(key)
	return "<none>" if p == null or p.is_local() else p.get_shown_use()


func test_swing_and_hold_replicate_to_host_and_other_clients() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var other := await join_client(host, OTHER_KEY)
	var key := client_key(client)
	await _give_and_select(client, key, "pickaxe")
	assert_true(await eventually(func() -> bool:
		var p := other.world.players.get_player_by_key(key)
		return p != null and p.held_item_id == "pickaxe"), "other client sees the pickaxe")
	var me := client.world.get_local_player()
	me.announce_use_anim("strike")
	for s: Session in [host, other]:
		assert_true(await eventually(func() -> bool: return _shown(s, key) == "strike", 3.0), "strike seen")
	assert_true(await eventually(func() -> bool:
		return _shown(host, key) == "" and _shown(other, key) == "", 3.0), "strike ends")
	me.announce_use_anim("hold")
	assert_eq(me.use_anim, "", "a pickaxe has no hold pose: refused")
	await _give_and_select(client, key, "scanner")
	assert_true(await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(key)
		return p != null and p.held_item_id == "scanner"), "host sees the scanner")
	me.announce_use_anim("hold")
	for s: Session in [host, other]:
		assert_true(await eventually(func() -> bool: return _shown(s, key) == "hold", 3.0), "hold seen")
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return _shown(late, key) == "hold", 3.0), "late joiner sees current hold")
	me.announce_use_anim("")
	for s: Session in [host, other, late]:
		assert_true(await eventually(func() -> bool: return _shown(s, key) == "", 3.0), "hold ends")


func test_late_joiner_does_not_replay_old_swings_and_bad_values_dropped() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var key := client_key(client)
	await _give_and_select(client, key, "pickaxe")
	var me := client.world.get_local_player()
	me.announce_use_anim("strike")
	await wait_seconds(1.0)
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool:
		var p := late.world.players.get_player_by_key(key)
		return p != null and p.held_item_id == "pickaxe"), "late sees pickaxe")
	await wait_seconds(0.3)
	assert_eq(_shown(late, key), "", "no replayed swing")
	me.use_anim = "teleport"
	assert_eq(me.use_anim, "", "unknown kinds are dropped by the setter")
