class_name ResourceNodeDef
extends ContentDef
## A harvestable world object (plant, rock outcrop, ore vein, crash debris).

## Which tool kind is needed: "" (bare hands), "pickaxe", "axe", "knife".
@export var tool_kind: String = ""
@export var required_tier: int = 0
@export var hits_to_break: int = 3
## Items granted when broken, {item_id: count}.
@export var drops: Dictionary = {}
## Seconds until it respawns after breaking (<= 0 = never).
@export var respawn_time: float = 300.0
@export_file("*.tscn") var scene_path: String = ""
## Placement hint for world generation: "flora", "rock", "ore", "debris".
@export var placement: String = "flora"
@export var color: Color = Color(0.6, 0.6, 0.6)
## Optional scannable id applied to the node instance (lets the scanner analyze it).
@export var scannable_id: String = ""
## Extra drops rolled on the host when the node breaks: {item_id: chance 0..1}, one of each on success
## (e.g. a seed from a wild plant).
@export var bonus_drops: Dictionary = {}
