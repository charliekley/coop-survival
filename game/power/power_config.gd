class_name PowerConfig
extends Resource
## Tunables for power networks, logistics and machine visuals (data/config/power.tres).

## Seconds between automatic item pushes from a machine's output buffer.
@export var transfer_interval: float = 1.0
## Max distance (m) between machines for an automatic item push.
@export var transfer_range: float = 4.5
## Time of day (0..1) at which solar panels peak; output follows a cosine and is 0 at night.
@export var solar_peak_time: float = 0.5
## Seconds between ore scans for an extractor that has no resource yet.
@export var rescan_interval: float = 2.0
## Radius (m) of the glowing power link cylinders.
@export var link_visual_radius: float = 0.03
## Height (m) above a machine's origin where power links attach.
@export var link_anchor_height: float = 1.6
## Color of the power link visuals.
@export var link_color: Color = Color(0.2, 0.9, 0.85, 1.0)
## Max distance (m) between a player and a machine they configure (assembler recipe, links, filters).
@export var configure_range: float = 6.0
## Wind turbine gusts: 0..1 shape over one gust period, mapped to wind_gust_min..wind_gust_max.
@export var wind_gust_curve: Curve
@export var wind_gust_min: float = 0.55
@export var wind_gust_max: float = 1.15
