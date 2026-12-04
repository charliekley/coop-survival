class_name SolarMachine
extends Machine
## Solar panel: output scales with daylight (cosine around noon, 0 at night).


func daylight() -> float:
	if world == null or world.time_service == null:
		return 0.0
	var t := world.time_service.get_time_of_day() - world.power.config.solar_peak_time
	return maxf(0.0, cos(t * TAU))


func get_power_output() -> float:
	return machine_def.power * daylight() if machine_def else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return output_now > 0.0


func machine_tick(_delta: float) -> void:
	set_status("Sunlight %d%%" % roundi(daylight() * PERCENT) if output_now > 0.0 else "No sunlight")
