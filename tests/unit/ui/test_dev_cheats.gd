extends NetTest
## --cheats playtest shortcuts: host-only, and each command does what it says.

const KEY := "local:host"


func test_cheats_on_host() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.time_service.paused = true
	assert_ne(DevCheats.run(w, KEY, "kit"), "")
	assert_true(w.unlocks.is_blueprint_unlocked(KEY, "bp_alien_alloy"))
	assert_true(w.inventory.get_player_inventory(KEY).count_of("alien_alloy") >= 4)
	var phase := w.time_service.storm.phase
	DevCheats.run(w, KEY, "storm")
	assert_eq(w.time_service.storm.phase, (phase + 1) % StormCycle.Phase.size())
	w.time_service.set_time(0.5)
	DevCheats.run(w, KEY, "time")
	assert_almost_eq(w.time_service.get_time_of_day(), 0.75, 0.001)
	w.survival.server_damage(KEY, 30.0)
	DevCheats.run(w, KEY, "refill")
	var s := w.survival.get_stats(KEY)
	assert_eq(float(s["health"]), float(s["max_health"]))
	assert_eq(DevCheats.run(w, KEY, "nope"), "")


func test_cheats_refused_on_client() -> void:
	var host := await start_host()
	var client := await join_client(host)
	assert_eq(DevCheats.run(client.world, "local:client", "kit"), "", "clients cannot cheat")
	assert_false(host.world.unlocks.is_blueprint_unlocked("local:client", "bp_alien_alloy"))
