class_name CropDef
extends Resource
## One plantable crop (data/config/farming.tres). Identified by its seed item.

@export var seed_item: String = ""
## Item(s) the ripe crop gives.
@export var harvest_item: String = ""
@export var harvest_count: int = 2
## Seeds returned on harvest (so a bed can be replanted); extra chance on top of the guaranteed ones.
@export var seed_return: int = 1
## Seconds of lit, watered growth from planting to ripe.
@export var grow_seconds: float = 600.0
## The wild counterpart: a resource node id whose material (glow, gloss) the crop's model is drawn with.
## The model itself is assets/models/crops/<seed_item>.glb, one mesh per stage.
@export var visual_node: String = ""
