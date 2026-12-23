class_name SolarMachine
extends Machine
## Solar panel: output scales with daylight (cosine around noon, 0 at night), cut by dust storms and local weather.


func daylight() -> float:
	if world == null or world.time_service == null:
		return 0.0
	var t := world.time_service.get_time_of_day() - world.power.config.solar_peak_time
	return maxf(0.0, cos(t * TAU)) * world.time_service.get_solar_mult(global_position)


func get_power_output() -> float:
	return machine_def.power * daylight() if machine_def else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return output_now > 0.0


func machine_tick(_delta: float) -> void:
	var text := "Sunlight %d%%" % roundi(daylight() * PERCENT) if output_now > 0.0 else "No sunlight"
	if world.time_service.storm.phase != StormCycle.Phase.CLEAR and output_now > 0.0:
		text += " (dust)"
	elif output_now > 0.0:
		var sky := world.time_service.weather.name_at(global_position)
		if sky != "":
			text += " (%s)" % sky.to_lower()
	set_status(text)
