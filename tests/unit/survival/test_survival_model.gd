extends GutTest
## Pure stat math.

var cfg: SurvivalConfig


func before_each() -> void:
	cfg = SurvivalConfig.new()


func _fresh() -> Dictionary:
	return SurvivalModel.new_stats(cfg, cfg.base_oxygen)


func test_oxygen_drains_when_not_breathable() -> void:
	var s := _fresh()
	SurvivalModel.step(s, 10.0, false, cfg.base_oxygen, cfg)
	assert_almost_eq(float(s["oxygen"]), cfg.base_oxygen - 10.0 * cfg.oxygen_drain_per_s, 0.001)


func test_oxygen_refills_and_clamps_in_air() -> void:
	var s := _fresh()
	s["oxygen"] = 5.0
	SurvivalModel.step(s, 1.0, true, cfg.base_oxygen, cfg)
	assert_almost_eq(float(s["oxygen"]), 5.0 + cfg.oxygen_refill_per_s, 0.001)
	SurvivalModel.step(s, 100.0, true, cfg.base_oxygen, cfg)
	assert_eq(float(s["oxygen"]), cfg.base_oxygen)


func test_capacity_shrink_clamps_oxygen() -> void:
	var s := _fresh()
	SurvivalModel.step(s, 0.1, true, 20.0, cfg)
	assert_eq(float(s["oxygen"]), 20.0)


func test_hunger_and_thirst_duration() -> void:
	var s := _fresh()
	SurvivalModel.step(s, cfg.hunger_duration_min * 60.0 * 0.5, true, cfg.base_oxygen, cfg)
	assert_almost_eq(float(s["hunger"]), cfg.max_hunger * 0.5, 0.01)
	assert_lt(float(s["thirst"]), float(s["hunger"]), "thirst drains faster")


func test_no_oxygen_damages_health() -> void:
	var s := _fresh()
	s["oxygen"] = 0.0
	var died := SurvivalModel.step(s, 2.0, false, cfg.base_oxygen, cfg)
	assert_false(died)
	assert_almost_eq(float(s["health"]), cfg.max_health - 2.0 * cfg.suffocation_damage_per_s, 0.001)
	assert_eq(SurvivalModel.dominant_cause(s), "suffocation")


func test_starvation_and_dehydration_stack() -> void:
	var s := _fresh()
	s["hunger"] = 0.0
	s["thirst"] = 0.0
	SurvivalModel.step(s, 1.0, true, cfg.base_oxygen, cfg)
	assert_almost_eq(float(s["health"]), cfg.max_health - cfg.starvation_damage_per_s - cfg.dehydration_damage_per_s, 0.001)


func test_death_at_zero_health() -> void:
	var s := _fresh()
	s["oxygen"] = 0.0
	s["health"] = 1.0
	assert_true(SurvivalModel.step(s, 5.0, false, cfg.base_oxygen, cfg))
	assert_eq(float(s["health"]), 0.0)


func test_regen_only_when_fed() -> void:
	var s := _fresh()
	s["health"] = 50.0
	SurvivalModel.step(s, 10.0, true, cfg.base_oxygen, cfg)
	assert_gt(float(s["health"]), 50.0)
	var t := _fresh()
	t["health"] = 50.0
	t["hunger"] = cfg.regen_min_hunger - 1.0
	SurvivalModel.step(t, 1.0, true, cfg.base_oxygen, cfg)
	assert_eq(float(t["health"]), 50.0)


func test_effects_clamped() -> void:
	var s := _fresh()
	s["hunger"] = 90.0
	s["health"] = 95.0
	SurvivalModel.apply_effects(s, {"hunger": 35.0, "health": 20.0, "oxygen": 500.0, "thirst": -500.0}, cfg.base_oxygen, cfg)
	assert_eq(float(s["hunger"]), cfg.max_hunger)
	assert_eq(float(s["health"]), cfg.max_health)
	assert_eq(float(s["oxygen"]), cfg.base_oxygen)
	assert_eq(float(s["thirst"]), 0.0)


func test_damage_and_dead_ignored() -> void:
	var s := _fresh()
	assert_false(SurvivalModel.damage(s, 30.0))
	assert_eq(float(s["health"]), 70.0)
	assert_true(SurvivalModel.damage(s, 500.0))
	s["dead"] = true
	s["health"] = 0.0
	SurvivalModel.apply_effects(s, {"health": 50.0}, cfg.base_oxygen, cfg)
	assert_eq(float(s["health"]), 0.0, "dead players are not healed by effects")


func test_well_fed_halves_need_drain_then_expires() -> void:
	var normal := _fresh()
	var fed := _fresh()
	SurvivalModel.apply_effects(fed, {"well_fed": 100.0}, cfg.base_oxygen, cfg)
	assert_eq(float(fed["well_fed"]), 100.0)
	SurvivalModel.step(normal, 60.0, true, cfg.base_oxygen, cfg)
	SurvivalModel.step(fed, 60.0, true, cfg.base_oxygen, cfg)
	var normal_loss := cfg.max_hunger - float(normal["hunger"])
	var fed_loss := cfg.max_hunger - float(fed["hunger"])
	assert_almost_eq(fed_loss, normal_loss * cfg.well_fed_drain_mult, 0.01, "hunger drains at half rate")
	assert_almost_eq(float(fed["well_fed"]), 40.0, 0.01, "timer counts down")
	SurvivalModel.step(fed, 50.0, true, cfg.base_oxygen, cfg)
	assert_eq(float(fed["well_fed"]), 0.0, "expires")
	# A shorter meal never shortens a longer buff.
	SurvivalModel.apply_effects(fed, {"well_fed": 300.0}, cfg.base_oxygen, cfg)
	SurvivalModel.apply_effects(fed, {"well_fed": 120.0}, cfg.base_oxygen, cfg)
	assert_eq(float(fed["well_fed"]), 300.0)
