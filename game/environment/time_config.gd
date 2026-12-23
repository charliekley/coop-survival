class_name TimeConfig
extends Resource
## Day/night clock tunables (data: `time_config.tres`).

## Real seconds per full in-game day.
@export var day_length_s: float = 1200.0
## Time of day (0 = midnight, 0.5 = noon) a brand-new world starts at.
@export_range(0.0, 1.0, 0.01) var start_time: float = 0.3
## Night is `time < night_end` or `time > night_start`.
@export_range(0.0, 1.0, 0.01) var night_end: float = 0.23
@export_range(0.0, 1.0, 0.01) var night_start: float = 0.77
## Seconds between periodic (unreliable) clock corrections to clients.
@export var sync_interval_s: float = 1.0
## Seconds before nightfall that `TimeService.dusk_warning` fires (HUD toast).
@export var dusk_warning_s: float = 45.0
## Sleeping: when every living player is in a cot at night, the clock jumps to `wake_time` (dawn).
@export_range(0.0, 1.0, 0.01) var wake_time: float = 0.26
## How close a sleeper must stay to their cot (m); walking away cancels sleep.
@export var sleep_range: float = 3.0
@export var cot_piece_id: String = "sleeping_cot"
## Other pieces that work as a cot (sleep, respawn point): the escape pod's built-in bunk.
@export var extra_cot_piece_ids: PackedStringArray = PackedStringArray(["pod_bunk", "crawler"])


func is_night_at(t: float) -> bool:
	return t < night_end or t > night_start


## True for pieces you can sleep in and respawn at.
func is_cot(piece_id: String) -> bool:
	return piece_id == cot_piece_id or extra_cot_piece_ids.has(piece_id)
@export_group("Weather")
## Dust storms: clear spell (random in [min, max] seconds) -> warning -> storm -> clear again.
@export var storms_enabled: bool = true
@export var storm_clear_min_s: float = 480.0
@export var storm_clear_max_s: float = 900.0
@export var storm_warning_s: float = 30.0
@export var storm_duration_s: float = 120.0
## Oxygen drains this much faster outside breathable air during a storm.
@export var storm_o2_drain_mult: float = 1.75
## Solar panels make this fraction of their output in a full storm (dust blocks the sun).
@export var storm_solar_mult: float = 0.35
## Extra fog at full storm, and the dust tint.
@export var storm_fog_density: float = 0.035
@export var storm_fog_color: Color = Color(0.78, 0.52, 0.3)
## Fraction of full storm shown during the warning (dust gathering on the horizon).
@export var storm_warning_intensity: float = 0.25
