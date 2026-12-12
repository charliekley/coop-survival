class_name StormCycle
extends RefCounted
## Pure dust-storm state machine: CLEAR (random length) -> WARNING -> STORM -> CLEAR.
## The server advances it with `auto = true`; clients only count down the phase the server sent.

enum Phase { CLEAR, WARNING, STORM }

var phase: int = Phase.CLEAR
## Seconds left in the current phase.
var time_left: float = 0.0
var config: TimeConfig
var rng := RandomNumberGenerator.new()


func setup(p_config: TimeConfig, seed_value: int) -> void:
	config = p_config
	rng.seed = seed_value
	enter(Phase.CLEAR)


func enter(p: int, seconds: float = -1.0) -> void:
	phase = p
	if seconds >= 0.0:
		time_left = seconds
		return
	match p:
		Phase.CLEAR:
			time_left = rng.randf_range(config.storm_clear_min_s, maxf(config.storm_clear_min_s, config.storm_clear_max_s))
		Phase.WARNING:
			time_left = config.storm_warning_s
		Phase.STORM:
			time_left = config.storm_duration_s


## Advances by `delta`. With `auto`, moves to the next phase when time runs out. Returns true if the
## phase changed.
func advance(delta: float, auto: bool) -> bool:
	time_left = maxf(0.0, time_left - delta)
	if not auto or time_left > 0.0:
		return false
	match phase:
		Phase.CLEAR:
			enter(Phase.WARNING)
		Phase.WARNING:
			enter(Phase.STORM)
		_:
			enter(Phase.CLEAR)
	return true


## 0 (clear) .. 1 (full storm), ramping up through the warning.
func intensity() -> float:
	match phase:
		Phase.WARNING:
			var k := 1.0 - time_left / maxf(config.storm_warning_s, 0.001)
			return config.storm_warning_intensity * k
		Phase.STORM:
			return 1.0
	return 0.0


func is_storm() -> bool:
	return phase == Phase.STORM
