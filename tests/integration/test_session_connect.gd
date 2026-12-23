extends NetTest
## Bootstrap multiplayer smoke: host + client over localhost ENet.


func test_client_connects_and_sees_host_player() -> void:
	var host := await start_host()
	var client := await join_client(host)
	assert_eq(host.players.size(), 2, "host sees 2 players")
	assert_eq(client.players.size(), 2, "client sees 2 players")
	assert_eq(client.world.info.get("seed"), 1234, "world info replicated")
	var ok := await eventually(func() -> bool: return client.world.players.get_all_players().size() == 2)
	assert_true(ok, "client has both player avatars")


func test_enet_never_starts_dropping_movement_updates() -> void:
	var host := await start_host()
	var client := await join_client(host)
	for link: ENetPacketPeer in [(host.multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(host.multiplayer.get_peers()[0]),
			(client.multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(1)]:
		assert_eq(int(link.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_DECELERATION)), EnetTransport.THROTTLE_DOWN)


func test_duplicate_player_key_rejected() -> void:
	var host := await start_host()
	var c2 := new_session("Dup")
	var failed := [false]
	c2.connection_failed.connect(func(_r: String) -> void: failed[0] = true)
	c2.start_client(EnetTransport.new(), "127.0.0.1:%d" % _port, {"player_key": "local:host", "display_name": "x"})
	assert_true(await eventually(func() -> bool: return failed[0], 5.0), "duplicate key rejected")
	assert_eq(host.players.size(), 1)


func test_save_and_reload_world_and_player_position() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var cp := client.world.players.get_local_player()
	cp.teleport(Vector3(10, 5, 10))
	host.world.inventory.server_give("local:client", "copper_ore", 7)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key("local:client")
		return p != null and p.global_position.distance_to(Vector3(10, 5, 10)) < 2.0)
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	# Restart the host from the save and rejoin.
	var host2 := await start_host({"new": false})
	assert_eq(host2.world.info.get("seed"), 1234, "seed restored from save")
	var client2 := await join_client(host2)
	var inv := client2.world.inventory.get_local_inventory()
	assert_not_null(inv)
	assert_eq(inv.count_of("copper_ore"), 7, "client inventory restored")
	var p2 := client2.world.players.get_local_player()
	assert_almost_eq(p2.global_position.x, 10.0, 2.0, "client position restored")
