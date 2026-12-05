class_name SkyConfig
extends Resource
## Sun, moons, fog and ambient tunables over the day (data: `sky_config.tres`).
## Gradients are sampled by time of day: 0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset.

@export var sun_color: Gradient
@export var ambient_color: Gradient
@export var fog_color: Gradient
@export var sun_azimuth_deg: float = 35.0
@export var sun_tilt_deg: float = 22.0
@export var moon_azimuth_deg: float = 200.0
@export var moon_tilt_deg: float = 30.0
@export var moon2_azimuth_deg: float = 120.0
@export var moon2_tilt_deg: float = 55.0
@export var moon_phase_offset: float = 0.04
@export var moon2_phase_offset: float = 0.76
@export var moon2_speed: float = 0.75
@export var sun_energy: float = 1.6
@export var moon_energy: float = 0.35
@export var moon_color: Color = Color(0.55, 0.65, 1.0)
@export var ambient_energy_day: float = 0.9
@export var ambient_energy_night: float = 0.55
## Sun elevation (sine of angle) over which day fades to night.
@export var twilight_range: Vector2 = Vector2(-0.12, 0.2)
@export var fog_density_day: float = 0.0012
@export var fog_density_night: float = 0.003
@export var volumetric_density_day: float = 0.008
@export var volumetric_density_night: float = 0.028
@export var glow_intensity_day: float = 0.6
@export var glow_intensity_night: float = 1.1
@export var exposure_day: float = 1.0
@export var exposure_night: float = 1.4
## Bioluminescence 0..1 target at full night.
@export var night_glow_strength: float = 1.0
