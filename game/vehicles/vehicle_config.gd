class_name VehicleConfig
extends Resource
## Rules shared by every vehicle (data/config/vehicles.tres): network checks, rescue and creatures.

@export_group("Network")
## Driver -> host and host -> others, in states per second.
@export var send_rate: float = 20.0
## Speed a driver may reach by the host's reckoning, as a share of the vehicle's fastest, and the
## burst (seconds at that speed) allowed after a stall. Shorter than a real hiccup on wifi and the driver is
## yanked back for nothing.
@export var speed_allowance: float = 1.35
@export var burst_seconds: float = 3.0
## A driver's position may sit this far under the ground, or rise this fast (m/s).
@export var sink_limit: float = 1.2
@export var rise_speed: float = 16.0
## No word from the driver for this long: the host treats the vehicle as standing still.
@export var silence_s: float = 1.5
@export_group("Reach")
@export var seat_reach: float = 6.0
@export var panel_reach: float = 6.5
@export_group("Rescue")
## Vehicles stay this far (m) from the edge of the ground.
@export var map_margin: float = 24.0
@export var watch_interval_s: float = 1.0
@export var recall_cost: float = 0.25
@export var recall_cooldown_s: float = 30.0
@export var free_cooldown_s: float = 5.0
@export var search_step: float = 2.0
@export var search_radius: float = 26.0
@export var level_degrees: float = 22.0
@export var exit_rings: PackedFloat32Array = PackedFloat32Array([0.9, 1.8, 3.0])
@export_group("Creatures")
## Bites on one vehicle closer together than this do nothing.
@export var bite_interval_s: float = 1.2
## After this many knocks the hunter gives up for `calm_s`.
@export var knocks_before_calm: int = 2
@export var calm_s: float = 25.0
@export var quiet_speed: float = 2.0
@export var nudge_reach: float = 7.0
