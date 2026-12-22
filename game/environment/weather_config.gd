class_name WeatherConfig
extends Resource
## Per-biome weather tunables (data: `weather_config.tres`).

## One per biome, in BiomeMap.IDS order.
@export var biomes: Array[WeatherSpec] = []
## The crystal cave's own air: always there, no spells.
@export var cave: WeatherSpec
## Meters outside the cave ring over which its air fades out.
@export var cave_blend: float = 9.0
## A local amount below this is not worth naming (HUD, forecasts, status lines).
@export_range(0.0, 1.0, 0.01) var notice_amount: float = 0.2
@export_group("View")
## Seconds between listener samples, and how fast the look follows (seconds to close ~63 %).
@export var sample_interval_s: float = 0.25
@export var follow_s: float = 3.0
## Seconds between look updates (a handful of environment values; never the sky's radiance map).
@export var apply_interval_s: float = 0.1
## Weather fog colour at full night, relative to its day colour.
@export_range(0.0, 1.0, 0.01) var night_fog: float = 0.12
## Loudness left of the weather loops indoors.
@export_range(0.0, 1.0, 0.01) var sheltered_gain: float = 0.3


func spec_for(biome: int) -> WeatherSpec:
	return biomes[biome] if biome >= 0 and biome < biomes.size() else null
