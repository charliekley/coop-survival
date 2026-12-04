extends NetTest
## Dust storms: the server cycles clear -> warning -> storm -> clear, clients follow (incl. late
## joiners), fog thickens, and oxygen drains faster outside breathable air during a storm.

const KEY := "local:host"


func test_cycle_order_and_intensity() -> void:
	var cfg := TimeConfig.new()
	var c := StormCycle.new()
	c.setup(cfg, 1)
	assert_eq(c.phase, StormCycle.Phase.CLEAR)
	assert_between(c.time_left, cfg.storm_clear_min_s, cfg.storm_clear_max_s)
	assert_eq(c.intensity(), 0.0)
	assert_true(c.advance(c.time_left, true))
	assert_eq(c.phase, StormCycle.Phase.WARNING)
	c.advance(cfg.storm_warning_s * 0.5, true)
	assert_almost_eq(c.intensity(), cfg.storm_warning_intensity * 0.5, 0.01, "dust gathers during the warning")
	c.advance(cfg.storm_warning_s, true)
	assert_eq(c.phase, StormCycle.Phase.STORM)
	assert_eq(c.intensity(), 1.0)
	c.advance(cfg.storm_duration_s, true)
	assert_eq(c.phase, StormCycle.Phase.CLEAR)
	# Without auto (clients) the phase never changes by itself.
	c.enter(StormCycle.Phase.STORM, 1.0)
	assert_false(c.advance(5.0, false))
	assert_eq(c.phase, StormCycle.Phase.STORM)


func test_storm_replicates_to_clients_and_late_joiners() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var phases: Array = []
	client.world.time_service.storm_changed.connect(func(p: int) -> void: phases.append(p))
	host.world.time_service.server_set_storm(StormCycle.Phase.STORM)
	var ok := await eventually(func() -> bool: return client.world.time_service.is_storm(), 5.0)
	assert_true(ok, "client sees the storm")
	assert_true(phases.has(StormCycle.Phase.STORM), "client UI is told")
	var late := await join_client(host, "local:late")
	ok = await eventually(func() -> bool: return late.world.time_service.is_storm(), 5.0)
	assert_true(ok, "late joiner gets the storm")
	ok = await eventually(func() -> bool: return client.world.environment.storm_amount > 0.99, 5.0)
	assert_true(ok, "fog follows the storm")


func test_storm_doubles_down_on_oxygen_outside_only() -> void:
	var cfg := SurvivalConfig.new()
	var calm := SurvivalModel.new_stats(cfg, cfg.base_oxygen)
	var stormy := SurvivalModel.new_stats(cfg, cfg.base_oxygen)
	SurvivalModel.step(calm, 10.0, false, cfg.base_oxygen, cfg, 1.0)
	SurvivalModel.step(stormy, 10.0, false, cfg.base_oxygen, cfg, 1.75)
	assert_almost_eq(cfg.base_oxygen - float(stormy["oxygen"]), (cfg.base_oxygen - float(calm["oxygen"])) * 1.75, 0.01)
	var inside := SurvivalModel.new_stats(cfg, cfg.base_oxygen)
	SurvivalModel.step(inside, 10.0, true, cfg.base_oxygen, cfg, 1.75)
	assert_eq(float(inside["oxygen"]), cfg.base_oxygen, "breathable air is unaffected")


func test_server_uses_storm_multiplier() -> void:
	var host := await start_host({}, KEY, true)
	var ts := host.world.time_service
	assert_eq(ts.get_o2_drain_mult(), 1.0)
	ts.server_set_storm(StormCycle.Phase.STORM)
	assert_eq(ts.get_o2_drain_mult(), ts.config.storm_o2_drain_mult)
	ts.server_set_storm(StormCycle.Phase.CLEAR)
	assert_eq(ts.get_o2_drain_mult(), 1.0)
