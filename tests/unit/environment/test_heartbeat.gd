extends NetTest
## The planet's heartbeat: pure timing from the world clock, a wave rolling out from the monolith, one
## `heartbeat` signal per beat on every peer, and host + client pulsing together without an RPC.

const ENV_SCENE: String = "res://game/environment/environment.tscn"


func _make_env(world_seed: int = 1234) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed)
	return env


func test_phase_and_beat_index_follow_the_clock() -> void:
	var period := 41.0
	assert_almost_eq(Heartbeat.phase(0.0, period), 0.0, 0.0001)
	assert_almost_eq(Heartbeat.phase(period * 3.0 + period * 0.25, period), 0.25, 0.0001)
	assert_eq(Heartbeat.beat_index(period * 3.0 + 1.0, period), 3)
	assert_eq(Heartbeat.beat_index(period * 3.0 - 0.01, period), 2)
	assert_almost_eq(Heartbeat.since_beat(period * 5.0 + 2.5, period), 2.5, 0.0001)


func test_envelope_rises_then_decays() -> void:
	var cfg := HeartbeatConfig.new()
	assert_eq(Heartbeat.envelope(-0.1, cfg.attack_s, cfg.decay_s), 0.0, "nothing before the wave arrives")
	assert_almost_eq(Heartbeat.envelope(cfg.attack_s, cfg.attack_s, cfg.decay_s), 1.0, 0.001, "peak after the attack")
	var later := Heartbeat.envelope(cfg.attack_s + cfg.decay_s, cfg.attack_s, cfg.decay_s)
	assert_almost_eq(later, exp(-1.0), 0.001, "exponential decay")
	assert_lt(Heartbeat.envelope(cfg.attack_s + cfg.decay_s * Heartbeat.DECAY_SPAN, cfg.attack_s, cfg.decay_s), 0.01, "over within the span")


func test_wave_reaches_far_places_later() -> void:
	var cfg := HeartbeatConfig.new()
	var beat := cfg.period_s * 10.0
	var d := 90.0
	var arrive := d / cfg.wave_speed
	assert_almost_eq(Heartbeat.strength(beat + cfg.attack_s, 0.0, cfg), 1.0, 0.001, "origin peaks first")
	assert_lt(Heartbeat.strength(beat + arrive * 0.5, d, cfg), 0.001, "still on its way")
	assert_almost_eq(Heartbeat.strength(beat + arrive + cfg.attack_s, d, cfg), 1.0, 0.001, "peaks on arrival")
	assert_lt(Heartbeat.strength(beat + cfg.period_s * 0.5, d, cfg), 0.01, "quiet between beats")


func test_environment_is_deterministic_from_the_clock() -> void:
	var a := _make_env()
	var b := _make_env()
	assert_eq(a.get_heartbeat_origin(), a.get_poi(a.heartbeat_config.origin_poi), "the beat starts at the monolith")
	assert_eq(a.get_heartbeat_origin(), b.get_heartbeat_origin())
	var clock := a.pulse_period() * 7.0 + 3.0
	a.set_world_clock(clock)
	b.set_world_clock(clock)
	assert_almost_eq(a.pulse_phase(), b.pulse_phase(), 0.000001)
	var probe := a.get_poi("crash_site")
	assert_almost_eq(a.pulse_strength_at(probe), b.pulse_strength_at(probe), 0.000001)
	assert_almost_eq(a.pulse_phase(), 3.0 / a.pulse_period(), 0.0001)


func test_heartbeat_signal_fires_once_per_beat() -> void:
	var env := _make_env()
	var beats: Array[int] = []
	env.heartbeat.connect(func(b: int) -> void: beats.append(b))
	var period := env.pulse_period()
	env.set_world_clock(period * 2.0 - 0.5)
	assert_eq(beats.size(), 0, "the first clock only synchronises")
	env.set_world_clock(period * 2.0 + 0.1)
	assert_eq(beats, [2] as Array[int], "beat 2")
	env.set_world_clock(period * 2.0 - 0.05)
	env.set_world_clock(period * 2.0 + 0.2)
	assert_eq(beats.size(), 1, "a small clock correction never repeats a beat")
	env.set_world_clock(period * 9.0 + 1.0)
	assert_eq(beats, [2, 9] as Array[int], "a long jump (sleep) fires once, with the current beat")
	env.set_world_clock(period * 1.0 + 1.0)
	env.set_world_clock(period * 2.0 + 0.1)
	assert_eq(beats, [2, 9, 2] as Array[int], "after a real rewind it beats again")


func test_world_seconds_combine_day_and_time() -> void:
	var t := TimeService.new()
	add_child_autofree(t)
	t.day = 3
	t.time_of_day = 0.25
	assert_almost_eq(t.get_world_seconds(), 2.25 * t.config.day_length_s, 0.001)


func test_host_and_client_pulse_together() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var beats: Array[int] = []
	client.world.environment.heartbeat.connect(func(b: int) -> void: beats.append(b))
	# Two seconds before a beat on the host's clock (same day); the jump is replicated reliably.
	var ts := host.world.time_service
	var period := host.world.environment.pulse_period()
	var day_len := ts.config.day_length_s
	var day_start := float(ts.day - 1) * day_len
	var beat := (floorf(ts.get_world_seconds() / period) + 2.0) * period
	ts.set_time((beat - 2.0 - day_start) / day_len)
	var ok := await eventually(func() -> bool:
		return absf(client.world.environment.get_world_clock() - host.world.environment.get_world_clock()) < 0.25, 5.0)
	assert_true(ok, "client clock follows the host")
	assert_almost_eq(client.world.environment.pulse_phase(), host.world.environment.pulse_phase(), 0.01, "same phase")
	beats.clear()
	ok = await eventually(func() -> bool: return not beats.is_empty(), 5.0)
	assert_true(ok, "the client's world beats too")
	assert_eq(beats[0] if not beats.is_empty() else -1, roundi(beat / period), "on the same beat as the host")
