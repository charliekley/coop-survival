class_name ObjectiveDef
extends Resource
## One step of the guided objective list (data: `data/config/objectives.tres`).

## "item" (have >= count in inventory or equipment), "blueprint" (unlocked), "piece" (any player
## has placed one), "log" (collected).
@export var kind: String = "item"
@export var target: String = ""
@export var count: int = 1
## Shown on the HUD; include the key to press.
@export var text: String = ""
## Optional GameEnvironment POI to point at while this is the current objective (compass marker).
@export var poi: String = ""
## Compass label for that marker.
@export var poi_label: String = ""
