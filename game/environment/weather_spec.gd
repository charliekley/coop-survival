class_name WeatherSpec
extends Resource
## One biome's own weather (data: `weather_config.tres`): how often it comes, how it looks and sounds, and
## its small gameplay effects. Every effect is the multiplier at full strength (1 = no effect); they fade
## in with the local amount, so walking out of a front or waiting it out always works.

## Particle look (AmbientDrift, `kind` in ambient_drift.gdshader).
enum Motes { SPORES, ASH, VORTEX, RAIN, STATIC, SILT }

@export var id: String = ""
@export var display_name: String = ""
## BiomeMap id this weather belongs to ("" = the cave, which always has its own air).
@export var biome: String = ""

@export_group("Schedule")
## Seconds of calm between spells, length of a spell, and how strong it gets (random in [x, y]).
@export var calm_s: Vector2 = Vector2(240.0, 480.0)
@export var spell_s: Vector2 = Vector2(120.0, 200.0)
@export var strength: Vector2 = Vector2(0.7, 1.0)
## Seconds to build up and to fade away (inside the spell).
@export var ramp_s: float = 25.0

@export_group("Look")
## The biome's everyday air: fog colour, how far the fog leans to it, and extra density.
@export var air_color: Color = Color(0.6, 0.6, 0.6)
@export_range(0.0, 1.0, 0.01) var air_tint: float = 0.0
@export var air_density: float = 0.0
## At full strength: fog colour (by day) and extra density (1/m, exponential fog).
@export var fog_color: Color = Color(0.6, 0.6, 0.6)
@export var fog_density: float = 0.01
## How much the fog covers the sky (0 = clear sky, 1 = a flat overcast).
@export_range(0.0, 1.0, 0.01) var overcast: float = 0.4
## Direct sun / moon light and ambient light left at full strength.
@export_range(0.0, 1.0, 0.01) var sun_mult: float = 0.7
@export_range(0.0, 1.5, 0.01) var ambient_mult: float = 1.0
## Share of the storm's wind in the grass and flora.
@export_range(0.0, 1.0, 0.01) var wind: float = 0.2
@export var motes: Motes = Motes.SPORES
## Share of the mote batch shown in calm weather and at full strength.
@export_range(0.0, 1.0, 0.01) var calm_motes: float = 0.0
@export_range(0.0, 1.0, 0.01) var spell_motes: float = 1.0
## Share of the storm dust particles (0 = none; badlands gale).
@export_range(0.0, 1.0, 0.01) var blown_dust: float = 0.0
## Brightness of the slanted light shafts by day.
@export_range(0.0, 1.0, 0.01) var shafts: float = 0.0

@export_group("Sound")
## Loop in the sound library and its linear gain at full strength.
@export var sound_id: String = ""
@export var sound_gain: float = 1.0

@export_group("Effects")
@export var solar_mult: float = 1.0
@export var collector_mult: float = 1.0
@export var wind_power_mult: float = 1.0
## How far hunters notice a player standing in it.
@export var sight_mult: float = 1.0
