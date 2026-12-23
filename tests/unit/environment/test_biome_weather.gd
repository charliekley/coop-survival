extends NetTest
## Each biome's own weather: spells ramp smoothly, the host owns them, clients and late joiners follow,
## they survive a save, and their gameplay effects stay local to the biome.

const KEY := "local:host"
const MEADOW := BiomeMap.Biome.MEADOW
const LONG := 1000.0


func _spec() -> WeatherSpec:
	var s := WeatherSpec.new()
	s.ramp_s = 10.0
	return s


## A spell in full swing: far from both of its ends.
func _hold(w: World, biome: int, strength: float = 1.0) -> void:
	w.time_service.weather.server_set(biome, true, LONG, strength)
	w.time_service.weather.spells[biome].time_left = LONG * 0.5
	w.time_service.weather.advance(0.0, false)


func test_spell_ramps_from_and_to_zero() -> void:
	var s := WeatherSpell.new()
	s.setup(_spec(), 5)
	assert_false(s.active)
	assert_eq(s.amount(), 0.0)
	s.advance(s.time_left, true)
	assert_true(s.active)
	assert_eq(s.amount(), 0.0, "nothing pops when a spell starts")
	var last := 0.0
	var step := s.length / 200.0
	var biggest := 0.0
	for i in 199:
		s.advance(step, false)
		biggest = maxf(biggest, absf(s.amount() - last))
		last = s.amount()
	assert_lt(biggest, 0.2, "no jumps inside a spell")
	assert_lt(last, 0.05, "faded out before the end")
	assert_false(s.advance(LONG, false), "clients never turn the weather by themselves")
	assert_eq(s.amount(), 0.0)


func test_restore_survives_bad_numbers() -> void:
	var s := WeatherSpell.new()
	s.setup(_spec(), 5)
	s.restore(true, INF, NAN, 7.0)
	assert_between(s.amount(), 0.0, 1.0)
	s.restore(true, 50.0, 20.0, 0.5)
	assert_eq(s.time_left, 20.0)


func test_config_covers_every_biome() -> void:
	var cfg := load(BiomeWeather.DEFAULT_CONFIG_PATH) as WeatherConfig
	assert_eq(cfg.biomes.size(), BiomeMap.IDS.size())
	var lib := Sfx.get_library()
	var names: Dictionary = {}
	for i in cfg.biomes.size():
		var s := cfg.biomes[i]
		assert_eq(s.biome, BiomeMap.IDS[i], "specs are in biome order")
		assert_not_null(lib.find(s.sound_id), s.id + " has a loop")
		assert_gt(s.calm_s.x, s.ramp_s, s.id)
		assert_between(s.sight_mult, 0.5, 1.0, s.id + " stays fair")
		names[s.display_name] = true
	assert_eq(names.size(), 4)
	assert_not_null(lib.find(cfg.cave.sound_id))


func test_replicates_to_clients_and_late_joiners() -> void:
	var host := await start_host()
	var client := await join_client(host)
	_hold(host.world, MEADOW, 0.8)
	host.world.time_service.weather._send(MEADOW)
	var ok := await eventually(func() -> bool:
		return client.world.time_service.weather.amounts()[MEADOW] > 0.75, 5.0)
	assert_true(ok, "client sees the drizzle")
	var late := await join_client(host, "local:late")
	ok = await eventually(func() -> bool:
		return late.world.time_service.weather.amounts()[MEADOW] > 0.75, 5.0)
	assert_true(ok, "late joiner sees it too")
	assert_eq(late.world.time_service.weather.name_at(Vector3(5, 0, 5)), "Drizzle")
	client.world.time_service.weather.server_set(MEADOW, false)
	assert_true(client.world.time_service.weather.spells[MEADOW].active, "clients can't change the weather")


func test_saved_with_the_clock() -> void:
	var host := await start_host({}, KEY, true)
	var ts := host.world.time_service
	_hold(host.world, BiomeMap.Biome.GROVE, 0.9)
	ts.server_set_storm(StormCycle.Phase.WARNING, 12.0)
	var data: Dictionary = JSON.parse_string(JSON.stringify(ts.serialize()))
	ts.weather.server_set(BiomeMap.Biome.GROVE, false)
	ts.server_set_storm(StormCycle.Phase.CLEAR)
	ts.deserialize(data)
	assert_true(ts.weather.spells[BiomeMap.Biome.GROVE].active)
	assert_almost_eq(ts.weather.spells[BiomeMap.Biome.GROVE].strength, 0.9, 0.001)
	assert_eq(ts.storm.phase, StormCycle.Phase.WARNING)
	assert_almost_eq(ts.storm.time_left, 12.0, 0.01)
	# A save from before there was local weather, and a damaged one.
	ts.deserialize({"time_of_day": 0.5, "day": 2})
	ts.deserialize({"weather": {"grove": ["x"]}, "storm": [9, 1]})
	assert_eq(ts.storm.phase, StormCycle.Phase.WARNING, "bad values are ignored")


func test_effects_are_local_and_yield_to_storms() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	var ts := w.time_service
	var here := Vector3(5, 0, 5)
	assert_eq(ts.weather.collector_at(here), 1.0, "calm skies change nothing")
	assert_eq(ts.weather.name_at(here), "")
	_hold(w, MEADOW)
	assert_gt(ts.weather.collector_at(here), 1.5, "rain fills the collector")
	assert_lt(ts.get_solar_mult(here), 1.0)
	assert_eq(ts.get_solar_mult(), 1.0, "without a place only the storm counts")
	assert_lt(ts.weather.sight_at(here), 1.0)
	var ore := w.environment.get_poi("ore_field")
	assert_almost_eq(ts.weather.collector_at(ore), 1.0, 0.1, "not raining in the badlands")
	ts.storm.enter(StormCycle.Phase.STORM, 50.0)
	ts.weather.advance(0.0, false)
	assert_eq(ts.weather.collector_at(here), 1.0, "a dust storm pushes local weather aside")


func test_hunters_see_less_far_in_thick_weather() -> void:
	var snap := {"key": "a", "pos": Vector3(20, 0, 0)}
	assert_false(CreatureAI.pick_target(Vector3.ZERO, [snap], 25.0).is_empty())
	snap["sight"] = 0.7
	assert_true(CreatureAI.pick_target(Vector3.ZERO, [snap], 25.0).is_empty())


func test_weather_station_forecasts_the_local_front() -> void:
	var host := await start_host({}, KEY, true)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.weather.server_set(MEADOW, false, 125.0)
	assert_eq(w.time_service.weather.forecast_at(Vector3(5, 0, 5)), "Drizzle in 2:05")
	var station := PowerTestHelper.spawn(w, "weather_station", Vector3(5, 0, 5))
	station.powered = true
	station.machine_tick(1.0)
	assert_string_contains(station.status_text, "Drizzle in 2:05")
