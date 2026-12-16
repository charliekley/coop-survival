extends NetTest
## Tech-tree creature drops: chitin from crawlers and mantises, glands from stalkers, given by the host.

const CKEY := "local:client"
const DROPS: Dictionary = {"wreck_crawler": "chitin_shard", "spire_mantis": "chitin_shard", "stalker": "stalker_gland"}


func test_defs_drop_tech_materials() -> void:
	for cid: String in DROPS:
		assert_gt(int(Content.get_creature(cid).drops.get(DROPS[cid], 0)), 0, "%s drops %s" % [cid, DROPS[cid]])


func test_killing_a_stalker_gives_the_killer_a_gland() -> void:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	await wait_physics_frames(5)
	var p := host.world.players.get_player_by_key(CKEY)
	var id := host.world.creatures.server_spawn("stalker", p.global_position + Vector3(30, 0, 30))
	host.world.creatures.server_damage(id, 100000.0, CKEY)
	assert_true(await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("stalker_gland") == 1), "client got the gland")
