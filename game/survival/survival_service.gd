class_name SurvivalService
extends WorldService
## Per-player survival stats: health, oxygen, hunger, thirst. Server simulates and sends each
## player their own stats. Death drops a backpack container with the inventory; respawn at the pod.
## OWNER: agent A (player/survival). STUB: implement the contract below.
##
## Oxygen drains unless world.is_breathable(player position). Base O2 capacity plus
## world.inventory.get_equipment_stat(key, "o2_capacity").

signal stats_changed(player_key: String, stats: Dictionary)
signal player_died(player_key: String, cause: String)
signal player_respawned(player_key: String)


func get_save_key() -> String:
	return "survival"


func serialize() -> Dictionary:
	return {}


func deserialize(_data: Dictionary) -> void:
	pass


## {"health", "max_health", "oxygen", "max_oxygen", "hunger", "thirst", "dead": bool}
func get_stats(_player_key: String) -> Dictionary:
	return {}


func get_local_stats() -> Dictionary:
	return get_stats(local_player_key())


func is_dead(_player_key: String) -> bool:
	return false


func server_damage(_player_key: String, _amount: float, _cause: String = "") -> void:
	pass


## Apply consumable effects, e.g. {"hunger": 30, "thirst": 10, "health": 5, "oxygen": 50}.
func server_apply_effects(_player_key: String, _effects: Dictionary) -> void:
	pass


## Client: respawn after death.
func request_respawn() -> void:
	pass
