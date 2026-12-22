class_name MusicConfig
extends Resource
## Adaptive score tunables (data: `music_config.tres`). The loops are made by tools/audio/generate_music.py.

const DIR: String = "res://assets/audio/music/"

@export_group("Time")
## Every loop has `bars` bars of `beats` beats and lasts `loop_s` (one planet heartbeat).
@export var loop_s: float = 41.0
@export var bars: int = 10
@export var beats: int = 4
## Bars a layer takes to fade in or out, and the (faster) bars for danger coming in.
@export var fade_bars: float = 2.0
@export var danger_fade_bars: float = 0.75
@export_group("Silence")
## Seconds before the first music of a session, length of a stretch of music, and of the silence after it.
@export var first_wait_s: float = 25.0
@export var play_s: Vector2 = Vector2(82.0, 135.0)
@export var rest_s: Vector2 = Vector2(150.0, 330.0)
@export_group("Mix")
## Level of the whole score under the game's sounds, and how far a stinger ducks the loops (dB).
@export var volume_db: float = -5.0
@export var duck_db: float = -5.0
@export var stinger_volume_db: float = -5.0
## Linear gains: base bed (day / night), biome colour, bed under danger, bed under the giant.
@export var bed_gain: float = 0.8
@export var biome_gain: float = 0.85
@export var home_gain: float = 0.9
@export var home_bed_gain: float = 0.25
@export var danger_bed_gain: float = 0.35
@export var awe_bed_gain: float = 0.35
@export_group("Danger")
## A hunter within `near` m is full danger, beyond `far` m none.
@export var danger_near: float = 10.0
@export var danger_far: float = 34.0
## Danger from which the tension layer starts, and seconds it stays after the last sign of a hunter.
@export var danger_start: float = 0.2
@export var danger_hold_s: float = 7.0
## Danger felt behind walls.
@export var sheltered_danger: float = 0.4
@export_group("Stingers")
## Seconds between two stingers of the same kind; metres at which a landmark counts as found.
@export var scan_cooldown_s: float = 50.0
@export var place_cooldown_s: float = 20.0
@export var story_cooldown_s: float = 12.0
@export var landmark_range: float = 42.0
@export var sample_interval_s: float = 0.25
