class_name Interactable
extends Node
## Attach as a child of any CollisionObject3D (on physics layer 4 "interactable" or any layer the
## player's aim ray hits) to make it respond to the local player's aim.
##
## Signals fire on the LOCAL client only. Handlers must not change world state directly: they call
## a service's request_*() method, which asks the server.
##
##   E key        -> interacted(player)
##   primary use  -> used(player, item_id)   (repeats every ItemDef.use_interval while held)

signal interacted(player: Player)
signal used(player: Player, item_id: String)

## Text shown under the crosshair, e.g. "Open storage". Empty = no E-interaction.
@export var prompt: String = ""
## Text shown when aiming with a tool, e.g. "Mine". Empty = none.
@export var use_prompt: String = ""
@export var max_distance: float = 3.5
## Lets one script handle many interactables: set to whatever identifies the target (entity id...).
var target_id: Variant = null


## Find the Interactable for a physics collider (checks the collider and its ancestors' children).
static func find_for(collider: Object) -> Interactable:
	var n := collider as Node
	var depth := 0
	while n != null and depth < 4:
		for c: Node in n.get_children():
			if c is Interactable:
				return c
		n = n.get_parent()
		depth += 1
	return null


## Override point for dynamic prompts (subclass or set `prompt` at runtime).
func get_prompt(_player: Player) -> String:
	return prompt


func get_use_prompt(_player: Player, _item_id: String) -> String:
	return use_prompt


func interact(player: Player) -> void:
	interacted.emit(player)


func use(player: Player, item_id: String) -> void:
	used.emit(player, item_id)
