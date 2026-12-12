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
## Resource node whose model is reused (scaled down) for the plant; "" = a procedural mushroom.
@export var visual_node: String = ""
## Colour of the procedural look / the cap of mushroom crops.
@export var color: Color = Color(0.4, 0.8, 0.5)
## Glows (emission) once ripe, e.g. lumen caps.
@export var glows: bool = false
