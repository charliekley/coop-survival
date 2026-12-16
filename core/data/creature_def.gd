class_name CreatureDef
extends ContentDef
## A creature type.

## AI behaviour id implemented in code: "passive_grazer", "night_predator", "guardian" (stalker
## logic at any hour, leashed to its spawn point by params.leash).
@export var behaviour: String = ""
@export_file("*.tscn") var scene_path: String = ""
@export var max_health: float = 50.0
@export var move_speed: float = 3.0
@export var run_speed: float = 6.0
@export var damage: float = 10.0
@export var attack_interval: float = 1.5
@export var aggro_range: float = 18.0
## Loot on death, {item_id: count}.
@export var drops: Dictionary = {}
## Spawn rules: {"time": "day"|"night"|"any", "max_alive": int, "min_dist_from_players": float}
@export var spawn: Dictionary = {}
@export var params: Dictionary = {}
