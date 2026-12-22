class_name DroneConfig
extends Resource
## Every number of the Petrel recon drone (data/config/drone.tres; docs/design/DRONE.md).

@export var display_name: String = "Petrel"
@export_group("Flight")
@export var cruise_speed: float = 11.0
@export var boost_speed: float = 16.0
@export var climb_speed: float = 5.0
@export var accel: float = 3.2
## Collision box (m) and the room it keeps to the ground.
@export var hull_size: Vector3 = Vector3(0.62, 0.24, 0.62)
@export var ground_clearance: float = 0.35
## Metres above the ground below it; over that it sinks back at `sink_speed`.
@export var ceiling: float = 32.0
@export var sink_speed: float = 7.0
## Rising ground lifts the drone this fast; anything steeper is a wall.
@export var terrain_climb: float = 9.0
## Distance (m) kept from the edge of the ground, the same as vehicles.
@export var map_margin: float = 24.0
@export var land_speed: float = 2.6
@export var fall_gravity: float = 9.8
@export_group("Battery")
## Watt-seconds. One power cell fills it.
@export var capacity: float = 2400.0
@export var hover_watts: float = 8.0
@export var cruise_watts: float = 10.0
@export var boost_mult: float = 2.0
@export var light_watts: float = 1.5
## Least charge (0..1) to take off, and where the readout starts to warn.
@export var min_launch: float = 0.1
@export var low_charge: float = 0.2
@export_group("Signal")
@export var signal_range: float = 160.0
## Link quality lost behind hills and under the cave roof, and to weather at full strength.
@export var hill_loss: float = 0.4
@export var cave_loss: float = 0.35
@export var storm_loss: float = 0.45
@export var static_loss: float = 0.5
@export var warn_signal: float = 0.3
## Seconds without any link before the drone turns round by itself.
@export var link_grace_s: float = 1.5
@export_group("Hazards")
## Heat: seconds over a vent until the motors cut out, seconds to cool down, and how high the hot air reaches.
@export var heat_seconds: float = 9.0
@export var cool_seconds: float = 12.0
@export var heat_height: float = 12.0
@export var heat_drain_mult: float = 1.6
## Push (m/s) of a dust gale and of a planet-wide storm at full strength, and the extra draw against them.
@export var gale_push: float = 5.0
@export var storm_push: float = 7.0
@export var wind_drain: float = 0.8
## Creatures notice a drone below this height, from this share of their usual range, and can hit it this high.
@export var notice_height: float = 7.0
@export var notice_share: float = 0.6
@export var strike_height: float = 4.5
@export_group("Return")
## Height kept over the ground on the way home, how near counts as caught, and how long it may take.
@export var return_height: float = 9.0
@export var catch_distance: float = 2.4
@export var return_timeout_s: float = 90.0
@export var stuck_seconds: float = 3.0
@export var stuck_tries: int = 3
## A drone that was knocked down or went flat answers Recall after this long on the ground.
@export var reboot_s: float = 90.0
@export_group("Survey")
@export var survey_interval_s: float = 0.5
@export var deposit_range: float = 60.0
@export var creature_range: float = 65.0
@export var hazard_range: float = 80.0
## Half angle of the view that tags things (degrees).
@export var view_degrees: float = 42.0
## Deposits of one kind closer together than this share a tag.
@export var cluster_radius: float = 14.0
@export var deposit_tag_s: float = 1800.0
@export var creature_tag_s: float = 90.0
@export var max_tags: int = 40
@export_group("Charging")
## Beside a powered machine the drone in a backpack takes this much (W), from this far.
@export var charge_watts: float = 30.0
@export var charge_range: float = 6.0
## Batteries are left alone below this.
@export var bank_floor: float = 0.25
@export_group("Network")
@export var send_rate: float = 20.0
@export var speed_allowance: float = 1.3
@export var burst_seconds: float = 1.2
@export var rise_speed: float = 14.0
@export var silence_s: float = 4.0
@export var pick_up_reach: float = 5.0
## Most drones in the world at once.
@export var max_drones: int = 12
