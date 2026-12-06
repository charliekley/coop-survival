class_name NodeSpawnRule
extends Resource
## One line of the resource node placement table (see GatherConfig.rules).

## ResourceNodeDef id to place.
@export var node_id: String = ""
@export var count: int = 10
## Point of interest to scatter around ("" = anywhere on the map).
@export var poi: String = ""
## Ring around the POI (meters). Ignored when `poi` is empty.
@export var radius_min: float = 0.0
@export var radius_max: float = 40.0
## Only place in this biome (BiomeMap.IDS: "meadow", "grove", "badlands", "barrens"; "" = any).
## Add new rules at the END of GatherConfig.rules: node ids are list positions, and saves keep them.
@export var biome: String = ""
