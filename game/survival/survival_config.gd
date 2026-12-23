class_name SurvivalConfig
extends Resource
## Tunables for SurvivalService (see data/config/survival.tres).

@export_group("Capacity")
@export var max_health: float = 100.0
## Base oxygen capacity in seconds; tanks add `o2_capacity` on top.
@export var base_oxygen: float = 60.0
@export var max_hunger: float = 100.0
@export var max_thirst: float = 100.0

@export_group("Survey rewards")
## Permanent per-suit milestones. The final bonus stacks with the first.
@export var reserve_sites: int = 1
@export var recycler_sites: int = 3
@export var deep_reserve_sites: int = 6
@export var reserve_capacity: float = 10.0
@export var recycler_saving: float = 0.15
@export var deep_reserve_capacity: float = 20.0

@export_group("Rates (per second)")
@export var oxygen_drain_per_s: float = 1.0
@export var oxygen_refill_per_s: float = 20.0
## The suit makes oxygen from the surface air when its intake is clear.
@export var filter_refill_per_s: float = 2.0
@export var cave_margin: float = 3.0
@export var rescue_bonus_rate: float = 0.5
@export var garden_bonus_rate: float = 0.7
## Real minutes for hunger / thirst to go from full to empty.
@export var hunger_duration_min: float = 32.0
@export var thirst_duration_min: float = 24.0
@export var suffocation_damage_per_s: float = 6.0
@export var starvation_damage_per_s: float = 1.0
@export var dehydration_damage_per_s: float = 1.5
@export var regen_per_s: float = 0.4
## Hunger/thirst drain multiplier while "well fed" (cooked meals).
@export var well_fed_drain_mult: float = 0.5
## Health only regenerates while hunger and thirst are above these and oxygen > 0.
@export var regen_min_hunger: float = 40.0
@export var regen_min_thirst: float = 40.0

@export_group("Hazard zones")
## Thermal vents (GameEnvironment.is_near_vent): health drains within this radius (m) ...
@export var vent_heat_radius: float = 4.0
@export var vent_heat_damage_per_s: float = 4.0
## ... reduced by this equipment stat (0..1, the suit layer: heat-shield weave, Tender mantle) ...
@export var heat_resist_stat: String = "heat_resist"
## ... and by this much (0..1) while a thermal tonic lasts (stats "heat_guard" seconds). Resistances
## stack multiplicatively: damage x (1 - suit) x (1 - tonic).
@export var heat_guard_resist: float = 0.5
## Equipment stat (0..1) that takes this fraction off the thin-air extra oxygen drain.
@export var thin_air_resist_stat: String = "thin_air_resist"
## Thin, cold air: oxygen drains this much faster outside in these biomes.
@export var thin_air_biomes: PackedStringArray = PackedStringArray(["barrens"])
@export var thin_air_o2_drain_mult: float = 1.6
## HUD line per active hazard id (SurvivalService.HAZARD_*).
@export var hazard_labels: Dictionary = {"heat": "Extreme heat", "thin_air": "Thin air", "spores": "Cave spores"}
## Appended to a hazard's HUD line while gear resists it (percent resisted).
@export var hazard_resist_format: String = "%s (%d%% shielded)"

@export_group("Side-grade gear")
## Equipment stat: fraction off creature damage (never more than `max_creature_guard`).
@export var creature_guard_stat: String = "creature_guard"
@export_range(0.0, 1.0) var max_creature_guard: float = 0.6
## Equipment stat: extra oxygen refill speed (1 = twice as fast), in clean air and pressurized rooms.
@export var refill_stat: String = "o2_refill"

@export_group("Respawn")
## "Relaxed" world difficulty (chosen when the world is created): multipliers on oxygen drain outside,
## hunger/thirst drain and creature damage.
@export var relaxed_o2_drain_mult: float = 0.5
@export var relaxed_needs_drain_mult: float = 0.5
@export var relaxed_creature_damage_mult: float = 0.5
@export var respawn_health: float = 50.0
@export var respawn_min_hunger: float = 30.0
@export var respawn_min_thirst: float = 30.0
## Respawning at your cot puts you this far beside it (m, along the cot's side) and this far up.
## Default: standing on the cot itself, which is always clear even when the cot is against a wall.
@export var cot_respawn_side: float = 0.0
@export var cot_respawn_lift: float = 0.8

@export_group("Backpack")
@export var recover_distance: float = 4.0
@export var backpack_slots: int = 32

@export_group("Network")
## Seconds between periodic stat snapshots to the owner.
@export var sync_interval_s: float = 0.25


func hunger_drain_per_s() -> float:
	return max_hunger / maxf(0.001, hunger_duration_min * 60.0)


func thirst_drain_per_s() -> float:
	return max_thirst / maxf(0.001, thirst_duration_min * 60.0)
