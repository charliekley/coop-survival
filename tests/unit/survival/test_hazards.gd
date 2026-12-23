extends NetTest
## Hazard zones (host-authoritative): vent heat burns, the barrens' thin air drains oxygen faster, and
## the client sees both in its stats.

const CKEY := "local:client"


func _move_client(host: Session, client: Session, pos: Vector3) -> void:
	client.world.players.get_local_player().teleport(pos)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CKEY)
		return p != null and p.global_position.distance_to(pos) < 3.0)


func _setup() -> Array:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	await wait_physics_frames(5)
	host.world.survival.time_scale = 0.0
	return [host, client]


## A spot of the given biome away from vents and breathable air (searched on a grid).
func _spot(env: GameEnvironment, biome: String) -> Vector3:
	var half := env.get_world_size() * 0.5 - 60.0
	var x := -half
	while x < half:
		var z := -half
		while z < half:
			var p := Vector3(x, env.get_height(x, z) + 1.5, z)
			if env.get_biome_id(x, z) == biome and not env.is_near_vent(p, 20.0) and not env.is_in_wreck_air(p):
				return p
			z += 16.0
		x += 16.0
	return Vector3.INF


func test_vent_heat_burns_and_client_sees_it() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var sites := host.world.environment.get_vent_sites()
	assert_gt(sites.size(), 0, "the world has vents")
	var v := sites[0]
	await _move_client(host, client, v + Vector3(1.0, 1.5, 0.0))
	var hp := float(sv.get_stats(CKEY)["health"])
	sv.server_tick(2.0)
	sv.server_flush()
	var after := float(sv.get_stats(CKEY)["health"])
	assert_almost_eq(hp - after, 2.0 * sv.config.vent_heat_damage_per_s, 0.5, "vent heat damage over time")
	assert_true(await eventually(func() -> bool:
		var st := client.world.survival.get_local_stats()
		return (st.get("hazards", PackedStringArray()) as PackedStringArray).has(SurvivalService.HAZARD_HEAT) \
				and absf(float(st.get("health", -1.0)) - after) < 0.01), "client sees the heat")
	assert_has(client.world.survival.hazard_lines(client.world.survival.get_local_stats()), "Extreme heat")


func test_thin_air_in_the_barrens_drains_oxygen_faster() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var meadow := _spot(host.world.environment, "meadow")
	var barrens := _spot(host.world.environment, "barrens")
	assert_ne(barrens, Vector3.INF, "found the barrens")
	await _move_client(host, client, meadow)
	var o0 := float(sv.get_stats(CKEY)["oxygen"])
	sv.server_tick(5.0)
	assert_eq(o0, float(sv.get_stats(CKEY)["oxygen"]), "free exploration in the meadow")
	await _move_client(host, client, barrens)
	var o1 := float(sv.get_stats(CKEY)["oxygen"])
	sv.server_tick(5.0)
	sv.server_flush()
	var thin := o1 - float(sv.get_stats(CKEY)["oxygen"])
	assert_almost_eq(thin, 5.0 * sv.config.oxygen_drain_per_s * sv.config.thin_air_o2_drain_mult, 0.05, "thin air multiplier")
	assert_true(await eventually(func() -> bool:
		var st := client.world.survival.get_local_stats()
		return (st.get("hazards", PackedStringArray()) as PackedStringArray).has(SurvivalService.HAZARD_THIN_AIR)),
			"client sees thin air")


func test_surface_filter_recovers_and_storm_interrupts_it() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	await _move_client(host, client, _spot(host.world.environment, "meadow"))
	sv.server_apply_effects(CKEY, {"oxygen": -30.0})
	var initial := float(sv.get_stats(CKEY).oxygen)
	sv.server_tick(3.0)
	var recovered := float(sv.get_stats(CKEY).oxygen)
	assert_almost_eq(recovered, initial + 3.0 * sv.config.filter_refill_per_s, 0.01)
	assert_eq(sv.get_stats(CKEY).o2_rate, 0.0)
	host.world.time_service.storm.enter(StormCycle.Phase.STORM)
	sv.server_tick(2.0)
	assert_lt(float(sv.get_stats(CKEY).oxygen), recovered)
	sv.server_flush()
	assert_true(await eventually(func() -> bool:
		return float(client.world.survival.get_local_stats().get("o2_rate", 0.0)) > 0.0))
