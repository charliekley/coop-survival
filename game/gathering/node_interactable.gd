class_name NodeInteractable
extends Interactable
## A resource node's crosshair prompt: "Mine Iron Vein", or why the tool in hand can't do it.

const TOO_HARD := "%s is too dense for the %s"

var def: ResourceNodeDef


func get_use_prompt(_player: Player, item_id: String) -> String:
	if is_refused(item_id):
		return TOO_HARD % [def.display_name, Content.item_name(item_id)]
	return use_prompt


## True when the held tool can never break this node (the prompt says so instead of offering it).
func is_refused(item_id: String) -> bool:
	return item_id != "" and Content.has_item(item_id) and GatherService.is_too_hard(Content.get_item(item_id), def)
