class_name WeatherSpell
extends RefCounted
## Pure state of one biome's weather: calm (random length) -> a spell that builds, holds and fades -> calm.
## The server advances it with `auto`; clients count down the spell the server sent. The amount is zero
## at both ends of a spell, so nothing pops when it starts or ends.

var active: bool = false
## Seconds left in, and total length of, the current calm or spell.
var time_left: float = 0.0
var length: float = 0.0
## Peak amount of the current spell (0..1).
var strength: float = 0.0
var spec: WeatherSpec
var rng := RandomNumberGenerator.new()


func setup(p_spec: WeatherSpec, seed_value: int) -> void:
	spec = p_spec
	rng.seed = seed_value
	enter(false)
	# The first calm is partly over already, so biomes don't all start their clocks together.
	time_left *= rng.randf_range(0.4, 1.0)


func enter(p_active: bool, seconds: float = -1.0, p_strength: float = -1.0) -> void:
	active = p_active
	var span := spec.spell_s if active else spec.calm_s
	length = seconds if seconds >= 0.0 else rng.randf_range(span.x, maxf(span.x, span.y))
	time_left = length
	strength = 0.0
	if active:
		strength = clampf(p_strength if p_strength >= 0.0 else rng.randf_range(spec.strength.x, spec.strength.y), 0.0, 1.0)


## Takes over a replicated or saved state.
func restore(p_active: bool, p_left: float, p_length: float, p_strength: float) -> void:
	active = p_active
	length = maxf(p_length, 0.0) if is_finite(p_length) else 0.0
	time_left = clampf(p_left, 0.0, length) if is_finite(p_left) else 0.0
	strength = clampf(p_strength, 0.0, 1.0) if active and is_finite(p_strength) else 0.0


## Returns true if the state changed (server only, with `auto`).
func advance(delta: float, auto: bool) -> bool:
	time_left = maxf(0.0, time_left - delta)
	if not auto or time_left > 0.0:
		return false
	enter(not active)
	return true


## 0 (calm) .. `strength`, with smooth ramps inside the spell.
func amount() -> float:
	if not active:
		return 0.0
	var ramp := maxf(minf(spec.ramp_s, length * 0.5), 0.001)
	return strength * smoothstep(0.0, ramp, time_left) * smoothstep(0.0, ramp, length - time_left)
