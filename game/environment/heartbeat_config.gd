class_name HeartbeatConfig
extends Resource
## The planet's heartbeat (data: `heartbeat_config.tres`): a gravimetric pulse every `period_s` seconds
## of world time. Each beat leaves `origin_poi` as a soft ring of light that rolls across the terrain,
## flora and teal seams, with a deep thump when it reaches the listener. Keep it subtle.

## Seconds between beats (story: 41; later acts may drift it).
@export var period_s: float = 41.0
## POI the wave starts from (falls back to the crash site when the world has none).
@export var origin_poi: String = "monolith"
## Wave front speed (m/s) and its envelope where it passes: rise time and exponential decay (s).
@export var wave_speed: float = 45.0
@export var attack_s: float = 0.35
@export var decay_s: float = 0.9
## Extra glow at the wave's peak, added to the night glow (0..1 scale of each material's glow).
@export_group("Glow")
@export var flora_gain: float = 0.8
@export var terrain_gain: float = 0.9
## Black-stone landmarks: their teal seams flare hardest.
@export var landmark_gain: float = 1.6
@export var node_gain: float = 0.35
@export var pool_gain: float = 0.6
## Landmark lights: energy multiplier at the wave's peak (1 + gain).
@export var light_gain: float = 1.5
@export_group("Sound")
@export var thump_sound_id: String = "heartbeat_thump"
## The thump plays when the local wave strength crosses this (0..1 of the envelope).
@export_range(0.0, 1.0, 0.05) var thump_threshold: float = 0.3
## Looping hum near these landmarks; it swells by `hum_pulse_db` with the wave.
@export var hum_sound_id: String = "landmark_hum"
@export var hum_landmarks: PackedStringArray = PackedStringArray(["monolith", "ruin_ring"])
@export var hum_pulse_db: float = 6.0
@export var hum_max_distance: float = 32.0
@export var hum_unit_size: float = 6.0
@export_group("Dust")
## Fine dust lifted around the listener as the wave passes (0 = off). Scaled by the particle preset.
@export var dust_amount: int = 48
@export var dust_radius: float = 9.0
@export var dust_rise: float = 0.9
@export var dust_lifetime: float = 2.4
@export var dust_color: Color = Color(0.75, 0.85, 0.9, 0.35)


## Seconds a beat's wave stays visible anywhere within `radius` of the origin.
func active_window(radius: float) -> float:
	return radius / maxf(wave_speed, 0.01) + attack_s + decay_s * Heartbeat.DECAY_SPAN
