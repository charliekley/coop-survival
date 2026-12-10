extends GutTest
## TimeService: day/night phases, day wrap, save round trip, config-driven tunables.


func _make() -> TimeService:
	var t := TimeService.new()
	add_child_autofree(t)
	return t


func test_config_drives_defaults() -> void:
	var t := _make()
	assert_eq(t.config.day_length_s, 1200.0, "20 minute day")
	assert_eq(t.time_of_day, t.config.start_time, "starts at configured time")


func test_night_thresholds_and_clock() -> void:
	var t := _make()
	t.time_of_day = 0.5
	assert_false(t.is_night(), "noon")
	t.time_of_day = 0.0
	assert_true(t.is_night(), "midnight")
	t.time_of_day = 0.9
	assert_true(t.is_night(), "late evening")
	t.time_of_day = 0.5
	assert_eq(t.get_clock_string(), "12:00")


func test_phase_changes_when_time_advances() -> void:
	var t := _make()
	t.time_of_day = 0.74
	t.advance(0.0)
	watch_signals(t)
	t.advance(0.05 * t.config.day_length_s)
	assert_signal_emitted_with_parameters(t, "phase_changed", [true])
	t.time_of_day = 0.21
	t.advance(0.0)
	t.advance(0.05 * t.config.day_length_s)
	assert_signal_emitted_with_parameters(t, "phase_changed", [false])


func test_day_counter_wraps() -> void:
	var t := _make()
	t.time_of_day = 0.99
	watch_signals(t)
	t.advance(0.02 * t.config.day_length_s)
	assert_eq(t.day, 2)
	assert_almost_eq(t.time_of_day, 0.01, 0.0001)
	assert_signal_emitted_with_parameters(t, "day_changed", [2])


func test_save_round_trip() -> void:
	var a := _make()
	a.time_of_day = 0.612
	a.day = 7
	var b := _make()
	b.deserialize(a.serialize())
	assert_almost_eq(b.time_of_day, 0.612, 0.0001)
	assert_eq(b.day, 7)
	assert_eq(b.get_save_key(), "time")


func test_deserialize_survives_missing_keys() -> void:
	var t := _make()
	t.deserialize({})
	assert_eq(t.day, 1)
	assert_between(t.time_of_day, 0.0, 1.0)


func test_dusk_warning_fires_once_before_night() -> void:
	var t := _make()
	var lead := t.config.dusk_warning_s / t.config.day_length_s
	t.time_of_day = t.config.night_start - lead * 2.0
	t.advance(0.0)
	assert_false(t.is_dusk())
	watch_signals(t)
	t.advance(t.config.dusk_warning_s * 1.5)
	assert_true(t.is_dusk(), "inside the warning window")
	assert_signal_emit_count(t, "dusk_warning", 1)
	t.advance(1.0)
	assert_signal_emit_count(t, "dusk_warning", 1, "only once")
	t.advance(t.config.dusk_warning_s)
	assert_true(t.is_night())
	assert_false(t.is_dusk())
	assert_signal_emit_count(t, "dusk_warning", 1)
