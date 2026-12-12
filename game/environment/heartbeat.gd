class_name Heartbeat
extends RefCounted
## Pure timing of the planet's heartbeat (see HeartbeatConfig). Everything is a function of the world
## clock (TimeService.get_world_seconds(), replicated with the time of day), so every peer pulses
## together without an RPC. Shared by GameEnvironment (signal, shader uniforms) and its audio.

## The envelope is treated as over after this many decay constants (e^-5 < 1 %).
const DECAY_SPAN: float = 5.0


## 0..1 position in the current beat cycle at the origin (0 = the beat).
static func phase(world_seconds: float, period: float) -> float:
	return fposmod(world_seconds, period) / period


## Number of beats since world time 0 (beat n happens at n * period).
static func beat_index(world_seconds: float, period: float) -> int:
	return floori(world_seconds / period)


## Seconds since the last beat left the origin.
static func since_beat(world_seconds: float, period: float) -> float:
	return fposmod(world_seconds, period)


## Wave strength 0..1 at `t` seconds after the wave front arrived (0 before it arrives).
static func envelope(t: float, attack: float, decay: float) -> float:
	if t <= 0.0:
		return 0.0
	var rise := smoothstep(0.0, maxf(attack, 0.0001), t)
	return rise * exp(-maxf(t - attack, 0.0) / maxf(decay, 0.0001))


## Wave strength 0..1 at `distance` meters from the origin at world time `world_seconds`.
static func strength(world_seconds: float, distance: float, cfg: HeartbeatConfig) -> float:
	var t := fposmod(world_seconds - distance / maxf(cfg.wave_speed, 0.01), cfg.period_s)
	return envelope(t, cfg.attack_s, cfg.decay_s)
