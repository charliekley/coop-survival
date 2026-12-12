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
## Richer/rarer by biome: biome id -> 0..1 chance a candidate spot in that biome is accepted (biomes not
## listed: 0). Needs the biome function like `biome`. Empty = no weighting.
@export var biome_weights: Dictionary = {}
## Rarity: chance (0..1) that each of the `count` nodes is placed at all.
@export_range(0.0, 1.0) var chance: float = 1.0
## Scatter around a random site of this group instead of `poi` (NodePlacer.generate `site_groups`, e.g.
## "vent_fields", "landmarks"); the ring is radius_min..radius_max. No sites -> nothing placed.
@export var site_group: String = ""
## Only on ground at least this steep (terrain normal Y <= this; 1 = any): seams in cliff and canyon walls.
@export_range(0.0, 1.0) var max_normal_y: float = 1.0
