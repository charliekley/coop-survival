class_name Scannable
extends Node
## Marks a node as scannable by the scanner tool. Put it next to an Interactable (same parent).
## `scannable_id` must match a ScannableDef in data/scannables/. `instance_key` must be unique and
## stable per placed instance (used to count fragments only once), e.g. "crash_fragment_3".

@export var scannable_id: String = ""
@export var instance_key: String = ""


static func find_for(collider: Object) -> Scannable:
	var n := collider as Node
	var depth := 0
	while n != null and depth < 4:
		for c: Node in n.get_children():
			if c is Scannable:
				return c
		n = n.get_parent()
		depth += 1
	return null
