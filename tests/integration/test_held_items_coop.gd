extends NetTest
## Other players see what a player holds: switching hotbar slots on a client swaps the held model on
## that player's avatar on the host (and on other clients), using the same item models as first person.


func _slot_of(s: Session, key: String, item_id: String) -> int:
	var inv: Inventory = s.world.inventory.get_inventory(InventoryService.player_inv_id(key))
	if inv == null:
		return -1
	for i in InventoryService.HOTBAR_SLOTS:
		if str(inv.get_slot(i).get("id", "")) == item_id:
			return i
	return -1


func _remote_shows(s: Session, key: String, item_id: String) -> bool:
	var p := s.world.players.get_player_by_key(key)
	if p == null or p.is_local() or p.held_item_id != item_id:
		return false
	var model := p.get_held_model()
	if item_id == "":
		return model == null
	return model != null and is_instance_valid(model) and model.is_inside_tree() \
		and (model.get_node_or_null("Model") != null) == (HeldItemModels.model_path(Content.get_item(item_id)) != "")


func _select(s: Session, slot: int) -> void:
	var me := s.world.get_local_player()
	me.selected_slot = slot
	me.selected_slot_changed.emit(slot)


func test_remote_avatar_shows_held_item_after_slot_switch() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var key := client_key(client)
	for id: String in ["pickaxe", "scanner"]:
		if _slot_of(host, key, id) < 0:
			host.world.inventory.server_give(key, id, 1)
	assert_true(await eventually(func() -> bool:
		return _slot_of(client, key, "pickaxe") >= 0 and _slot_of(client, key, "scanner") >= 0), "client got both tools")
	var pick_slot := _slot_of(client, key, "pickaxe")
	var scan_slot := _slot_of(client, key, "scanner")
	assert_lt(pick_slot, InventoryService.HOTBAR_SLOTS, "pickaxe in the hotbar")

	_select(client, pick_slot)
	assert_true(await eventually(func() -> bool: return _remote_shows(host, key, "pickaxe")),
		"host sees the client holding the pickaxe model")
	var pick_model := host.world.players.get_player_by_key(key).get_held_model()

	_select(client, scan_slot)
	assert_true(await eventually(func() -> bool: return _remote_shows(host, key, "scanner")),
		"host sees the model swap to the scanner")
	assert_ne(host.world.players.get_player_by_key(key).get_held_model(), pick_model, "a new model was built")

	var empty := -1
	var inv: Inventory = client.world.inventory.get_inventory(InventoryService.player_inv_id(key))
	for i in InventoryService.HOTBAR_SLOTS:
		if str(inv.get_slot(i).get("id", "")) == "":
			empty = i
			break
	if empty >= 0:
		_select(client, empty)
		assert_true(await eventually(func() -> bool: return _remote_shows(host, key, "")),
			"empty hand shows no model")


func test_avatar_hand_socket_follows_the_arm() -> void:
	var avatar := AstronautModel.new()
	avatar.setup("local:someone")
	add_child_autofree(avatar)
	var hand := avatar.get_hand()
	assert_not_null(hand, "avatar has a hand socket")
	var rest := hand.global_position
	avatar.set_holding(true, HeldItemModels.grip_tilt(Content.get_item("pickaxe")))
	assert_true(avatar.is_holding())
	assert_lt(hand.global_position.z, rest.z, "raised arm brings the hand forward")
	assert_gt(hand.global_position.y, rest.y, "and up")
	# Swung tools stand upright: the model's -Z (handle to head) points mostly up in the hand.
	var up := -hand.global_transform.basis.z
	assert_gt(up.y, 0.5, "pickaxe held head-up")
	avatar.set_holding(true, HeldItemModels.grip_tilt(Content.get_item("scanner")))
	var fwd := -hand.global_transform.basis.z
	assert_lt(fwd.z, -0.9, "scanner points ahead")
