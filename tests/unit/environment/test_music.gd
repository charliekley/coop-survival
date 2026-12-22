extends GutTest
## Adaptive score: the mixer's decisions (bar lines, silence, danger) and the shipped loop files.

const DT := 0.05


func _mixer() -> MusicMixer:
	var cfg := MusicConfig.new()
	cfg.first_wait_s = 5.0
	cfg.play_s = Vector2(60, 60)
	cfg.rest_s = Vector2(100, 100)
	var m := MusicMixer.new()
	m.setup(cfg, 1)
	return m


## Runs the mixer with a simulated playhead; returns the seconds at which it re-planned.
func _run(m: MusicMixer, seconds: float, clock: Array) -> Array:
	var plans: Array = []
	var t := 0.0
	while t < seconds:
		t += DT
		clock[0] = fposmod(float(clock[0]) + DT, m.config.loop_s) if m.playing else 0.0
		if m.advance(DT, clock[0]):
			plans.append(clock[0])
	return plans


func test_starts_plays_and_leaves_silence() -> void:
	var m := _mixer()
	var clock := [0.0]
	_run(m, 4.0, clock)
	assert_false(m.playing, "silence first")
	_run(m, 25.0, clock)
	assert_true(m.playing)
	assert_almost_eq(m.gains[MusicMixer.Layer.DAY], m.config.bed_gain, 0.01)
	assert_gt(m.gains[MusicMixer.Layer.MEADOW], 0.5, "the biome's own colour")
	assert_eq(m.gains[MusicMixer.Layer.TENSION], 0.0)
	_run(m, 55.0, clock)
	assert_false(m.playing, "and then nothing for a while")
	assert_true(m.is_silent())


func test_changes_land_on_bar_lines() -> void:
	var m := _mixer()
	var clock := [0.0]
	_run(m, 8.0, clock)
	m.home = true
	var bar := m.bar_seconds()
	for at: float in _run(m, 30.0, clock):
		assert_lt(fposmod(at, bar), DT * 2.0, "re-planned on a bar line")
	assert_gt(m.gains[MusicMixer.Layer.HOME], 0.8)
	assert_eq(m.gains[MusicMixer.Layer.MEADOW], 0.0, "indoors the biome steps back")


func test_danger_breaks_the_silence_and_lets_go() -> void:
	var m := _mixer()
	var clock := [0.0]
	m.danger = 1.0
	_run(m, 4.5, clock)
	assert_true(m.playing)
	assert_true(m.is_tense())
	assert_gt(m.gains[MusicMixer.Layer.TENSION], 0.9, "in within a bar or so")
	m.danger = 0.0
	_run(m, m.config.danger_hold_s * 0.5, clock)
	assert_true(m.is_tense(), "holds on for a moment")
	_run(m, 25.0, clock)
	assert_false(m.is_tense())
	assert_eq(m.gains[MusicMixer.Layer.TENSION], 0.0)


func test_night_swaps_the_bed_and_gains_never_stack_up() -> void:
	var m := _mixer()
	var clock := [0.0]
	var loudest := 0.0
	for step: Array in [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 1.0, 0.0], [1.0, 0.0, 1.0], [0.5, 1.0, 1.0]]:
		m.night = step[0]
		m.danger = step[1]
		m.awe = step[2]
		for i in 20:
			_run(m, 1.0, clock)
			var sum := 0.0
			for g: float in m.gains:
				sum += g
			loudest = maxf(loudest, sum)
	# Each loop peaks at or below 0.45 of full scale (generate_music.py --check), and the score has its own
	# volume and duck under that.
	assert_lt(loudest * 0.45 * db_to_linear(m.config.volume_db), 1.0, "cannot clip even if every peak met")


func test_loops_share_one_length() -> void:
	var cfg := load(MusicDirector.CONFIG_PATH) as MusicConfig
	assert_not_null(cfg)
	assert_eq(MusicMixer.FILES.size(), int(MusicMixer.Layer.COUNT))
	for f: String in MusicMixer.FILES:
		var s := load(MusicConfig.DIR + f + ".ogg") as AudioStreamOggVorbis
		assert_not_null(s, f)
		if s != null:
			assert_almost_eq(s.get_length(), cfg.loop_s, 0.0005, f + " loops on the bar")
	for f: String in MusicDirector.STINGER_FILES.values():
		assert_not_null(load(MusicConfig.DIR + f + ".ogg"), f)


func test_stinger_kinds() -> void:
	assert_eq(MusicDirector.kind_for_scan("landmark_monolith"), "place")
	assert_eq(MusicDirector.kind_for_scan("bio_stalker"), "scan")
	assert_eq(MusicMixer.danger_at(5.0, 10.0, 34.0), 1.0)
	assert_eq(MusicMixer.danger_at(50.0, 10.0, 34.0), 0.0)
