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
## Sleeping: when every living player is in a cot at night, the clock jumps to `wake_time` (dawn).
@export_range(0.0, 1.0, 0.01) var wake_time: float = 0.26
## How close a sleeper must stay to their cot (m); walking away cancels sleep.
@export var sleep_range: float = 3.0
@export var cot_piece_id: String = "sleeping_cot"


func is_night_at(t: float) -> bool:
	return t < night_end or t > night_start
