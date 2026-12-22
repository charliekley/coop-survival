class_name HorizonGiantConfig
extends Resource
## Tunables of the Cradleback, the giant that walks past outside the rim (horizon_giant_config.tres).

@export_group("Schedule")
## World days until the first pass may start (1.2 = the dawn of day 2).
@export var first_after_days: float = 1.2
## Days between passes (min, max).
@export var gap_days: Vector2 = Vector2(2.2, 3.6)
## Days until another try when a pass was cut short (everyone slept through it).
@export var retry_days: float = 0.4
## Every n-th pass goes along the rim instead of the far horizon.
@export var close_every: int = 3
## Time-of-day windows a pass may start in.
@export var dawn: Vector2 = Vector2(0.235, 0.285)
@export var dusk: Vector2 = Vector2(0.69, 0.755)
## After the first sighting, local weather at least this strong around a player also opens a window.
@export var weather_amount: float = 0.75
## Seconds between the host's schedule checks.
@export var check_interval_s: float = 1.0

@export_group("Path")
@export var speed: float = 4.06
## Metres walked in one pass (x = far, y = close).
@export var length: Vector2 = Vector2(960.0, 880.0)
## Gap between the edge of the playable square and the line it walks (x = far, y = close). It must stay
## wider than the animal's own half width, so no foot can ever come down inside.
@export var clearance: Vector2 = Vector2(320.0, 165.0)
@export var half_width: float = 120.0
## Height of the ground it walks on.
@export var base_height: Vector2 = Vector2(10.0, 0.0)
## Seconds it takes to come out of the haze and to go back into it.
@export var fade_s: float = 28.0
## Random turn (radians) away from the sun's bearing.
@export var bearing_spread: float = 0.5
## A close pass picks the side where the players are, if they are at least this far from the middle.
@export var side_min_distance: float = 80.0

@export_group("Presence")
## Seconds of one full walk cycle; each of the six feet lands once in it.
@export var gait_s: float = 30.0
## Metres per cycle in the model's own units; times `scale` it must equal speed * gait_s or the feet slide.
@export var stride: float = 84.0
## Size of the model (1 = 236 m tall).
@export var scale: float = 1.45
@export var first_call_s: float = 16.0
@export var call_every_s: float = 53.0
@export var sound_speed: float = 343.0
@export var tremor_range: float = 1100.0
## Camera shake (radians) right under a footfall; falls off to nothing at `tremor_range`.
@export var tremor_angle: float = 0.006
@export var tremor_s: float = 1.3
@export var tremor_hz: float = 7.0
## Share of the haze colour in its silhouette (x = far, y = close).
@export var haze: Vector2 = Vector2(0.42, 0.3)
## Haze share seen through a full dust storm or thick local weather.
@export var murk_haze: float = 0.9
@export var look_interval_s: float = 0.2

@export_group("Wildlife")
@export var hush_call_s: float = 7.0
@export var hush_step_s: float = 2.6
## Animals this near to a landing foot stop for it.
@export var hush_step_range: float = 380.0

@export_group("Scan")
## Scanner reach (m) to the middle of the body.
@export var scan_reach: float = 1500.0
## Half extents of the ellipsoid the scanner has to point into (across, up, along).
@export var aim_extents: Vector3 = Vector3(75.0, 95.0, 250.0)
@export var body_height: float = 215.0
## It must have come this far out of the haze.
@export var scan_presence: float = 0.4
@export var sight_ray_m: float = 700.0


func pick(pair: Vector2, close: bool) -> float:
	return pair.y if close else pair.x


func duration(close: bool) -> float:
	return pick(length, close) / maxf(speed, 0.01)
