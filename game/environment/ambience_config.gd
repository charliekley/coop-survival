class_name AmbienceConfig
extends Resource
## Per-biome ambience loops (data: `ambience_config.tres`). AudioDirector crossfades them by the biome
## weights at the listener (GameEnvironment.get_biome_weights), on top of the day/night bed.
## Vectors are per biome in BiomeMap order: (meadow, grove, badlands, barrens).

## Sound ids (assets/audio/sound_library.tres) of each biome's loop, in BiomeMap order.
@export var biome_sounds: PackedStringArray = PackedStringArray(["ambient_meadow", "ambient_grove", "ambient_badlands", "ambient_barrens"])
## Linear gain of each biome loop by day and at full night (the loop's own volume_db applies on top).
@export var day_gain: Vector4 = Vector4(1.0, 0.6, 1.0, 0.7)
@export var night_gain: Vector4 = Vector4(0.6, 1.0, 0.8, 1.0)
## Linear gain of the old day/night bed loops under the biome layers.
@export var bed_gain: float = 0.6
## Seconds between listener biome samples, and how fast volumes follow (seconds to close ~63 %).
@export var sample_interval_s: float = 0.25
@export var follow_s: float = 1.5


## Target linear gain of each biome loop for biome `weights` at night amount `night` (0 day .. 1 night).
func gains(weights: Vector4, night: float) -> Vector4:
	var n := clampf(night, 0.0, 1.0)
	return weights * (day_gain * (1.0 - n) + night_gain * n)
