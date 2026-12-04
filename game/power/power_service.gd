class_name PowerService
extends WorldService
## Power networks and machine simulation. Machines are build pieces whose root script extends
## Machine (game/power/machine.gd). Networks = connected components of machines within link range.
## The server ticks all machines (they keep working while players are elsewhere, as long as the
## world is running). OWNER: agent E (power/automation). STUB: implement the contract below.

signal networks_changed


func register_machine(_m: Machine) -> void:
	pass


func unregister_machine(_m: Machine) -> void:
	pass


func get_machines() -> Array[Machine]:
	return []


func is_powered(_m: Machine) -> bool:
	return false


## {"produced": float, "consumed": float, "machines": int} for the network containing m.
func get_network_stats(_m: Machine) -> Dictionary:
	return {"produced": 0.0, "consumed": 0.0, "machines": 0}
