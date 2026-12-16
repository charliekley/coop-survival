extends NetTest
## Co-op pings: a client marks a spot, the host validates it and every peer sees it.

const CLIENT_KEY := "local:client"
const HOST_KEY := "local:host"


func test_client_ping_reaches_everyone() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var cp := client.world.get_local_player()
	var target := cp.global_position + Vector3(10, 0, 5)
	client.world.players.request_ping(target)
	var ok := await eventually(func() -> bool:
		return host.world.players.pings.has(CLIENT_KEY) and client.world.players.pings.has(CLIENT_KEY), 5.0)
	assert_true(ok, "host and client both have the ping")
	assert_true((host.world.players.pings[CLIENT_KEY]["pos"] as Vector3).is_equal_approx(target))
	var active := client.world.players.get_active_pings()
	assert_eq(active.size(), 1)
	assert_eq(active[0]["key"], CLIENT_KEY)


func test_server_rejects_far_and_spammed_pings() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var svc := host.world.players
	var me := host.world.get_local_player().global_position
	assert_false(svc.server_ping(HOST_KEY, me + Vector3(svc.ping_max_distance + 10.0, 0, 0)), "too far")
	assert_false(svc.server_ping("local:nobody", me), "unknown player")
	assert_true(svc.server_ping(HOST_KEY, me + Vector3(3, 0, 0)))
	assert_false(svc.server_ping(HOST_KEY, me + Vector3(4, 0, 0)), "rate limited")


func test_pings_expire() -> void:
	var host := await start_host({}, HOST_KEY, true)
	var svc := host.world.players
	svc.ping_lifetime_s = 0.05
	assert_true(svc.server_ping(HOST_KEY, host.world.get_local_player().global_position + Vector3(2, 0, 0)))
	assert_eq(svc.get_active_pings().size(), 1)
	var gone := await eventually(func() -> bool: return svc.get_active_pings().is_empty(), 2.0)
	assert_true(gone, "gone after its lifetime")
