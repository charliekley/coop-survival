class_name OxygenatorMachine
extends Machine
## Oxygenator: while powered, air within params.radius is breathable (PowerService registers the provider).


func pre_tick(_delta: float) -> void:
	_wants_power = true


func provides_air_at(pos: Vector3) -> bool:
	if not powered or machine_def == null:
		return false
	var radius := float(machine_def.params.get("radius", 0.0))
	return global_position.distance_squared_to(pos) <= radius * radius


func machine_tick(_delta: float) -> void:
	set_status("Oxygenating" if powered else "No power")
