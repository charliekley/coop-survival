class_name VehicleTuning
extends Resource
## How one vehicle drives, what it spends and how big it is (data/config/vehicle_*.tres). Speeds in m/s,
## angles in degrees, energy in joules. Vehicles face -Z; their origin is on the ground between the wheels.

@export var display_name: String = ""
@export_group("Body")
## Collision hull for driving: size, and how high its underside sits (lower things are driven over).
@export var hull_size: Vector3 = Vector3(1.6, 0.9, 2.5)
@export var clearance: float = 0.5
@export var wheelbase: float = 1.8
@export var track: float = 1.4
## Tallest edge the wheels roll up.
@export var step_height: float = 0.65
@export_group("Speed")
@export var top_speed: float = 14.0
## 0 = no boost.
@export var boost_speed: float = 19.0
@export var reverse_speed: float = 5.0
@export var limp_speed: float = 2.5
@export var acceleration: float = 9.0
@export var brake_deceleration: float = 18.0
@export var coast_deceleration: float = 3.5
## Share of top speed lost on the steepest drivable climb.
@export_range(0.0, 0.9) var climb_slowdown: float = 0.4
@export_group("Steering and grip")
@export var turn_radius: float = 4.5
@export var turn_rate_slow: float = 1.9
@export var turn_rate_fast: float = 1.05
## Turning on the spot (rad/s): tracks do it well, wheels hardly.
@export var pivot_rate: float = 0.3
@export var steer_speed: float = 4.5
@export var side_grip: float = 6.0
@export var side_grip_braking: float = 1.4
@export var full_grip_degrees: float = 30.0
@export var no_grip_degrees: float = 43.0
@export_group("Energy")
@export var joules_per_metre: float = 4.0
@export var boost_energy_mult: float = 2.0
@export var light_watts: float = 2.0
@export var start_charge: float = 0.6
## A parked vehicle links to machines this close.
@export var link_range: float = 8.0
@export var charge_watts: float = 60.0
## Banks below this share are not tapped to charge a vehicle.
@export var bank_floor: float = 0.25
## Share a vehicle keeps for itself when it feeds a camp (1 = never feeds anything).
@export var feed_reserve: float = 1.0
## Life support while somebody is in the cabin.
@export var cabin_watts: float = 0.0
@export var swaps_cells: bool = true
@export_group("Hull")
@export var safe_impact: float = 7.0
@export var impact_damage: float = 0.02
## Share of a creature's bite that still reaches the rider.
@export var bite_share: float = 0.35
@export var bite_hull_damage: float = 0.05
## A bite shoves the vehicle this fast.
@export var bite_shove: float = 3.0
## Animals with at most this much health are nudged aside; bigger ones stop the vehicle.
@export var nudge_health: float = 45.0
@export var nudge_damage: float = 6.0
@export var repair_cost: Dictionary = {"metal_plate": 2}
@export_group("Riders")
## How much further hunters notice a moving vehicle than a person.
@export var noise_range_mult: float = 1.7
@export var exit_speed: float = 1.2
## Seat cushions in vehicle space. The first drives.
@export var seats: PackedVector3Array = PackedVector3Array([Vector3(0, 0.75, 0.1)])
## Turn of each seat in degrees (0 = facing forward).
@export var seat_yaws: PackedFloat32Array = PackedFloat32Array([0.0])
@export var eye_height: float = 0.76
@export var look_yaw_limit: float = 150.0
@export var chase_offset: Vector3 = Vector3(0, 2.4, 5.2)
@export var chase_look: Vector3 = Vector3(0, 1.1, -1.5)


func full_grip_angle() -> float:
	return deg_to_rad(full_grip_degrees)


func no_grip_angle() -> float:
	return deg_to_rad(no_grip_degrees)


func fastest() -> float:
	return maxf(top_speed, boost_speed)
