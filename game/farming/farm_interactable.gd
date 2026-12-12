class_name FarmInteractable
extends Interactable
## Interactable whose prompt is asked from the owning farm machine (it depends on state and the held item).

var prompt_provider: Callable


func get_prompt(player: Player) -> String:
	return str(prompt_provider.call(player)) if prompt_provider.is_valid() else prompt
