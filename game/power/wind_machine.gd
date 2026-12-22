class_name WindMachine
extends Machine
## Wind turbine: MachineDef.power x height factor x biome factor x gust, stronger in dust storms.
## params: height_ref / height_span (m) map the turbine's height to height_min..height_max, biome_mult
## {biome id: mult}, storm_mult, gust_period (s), rotor_speed (rad/s at full output, visuals).
## Gusts follow PowerConfig.wind_gust_curve over one period (phase offset per turbine).

const PHASE_SPREAD := 0.137

var _wind_time: float = 0.0


func height_factor() -> float:
	var p := machine_def.params
	var span := maxf(0.01, float(p.get("height_span", 30.0)))
	var t := clampf((global_position.y - float(p.get("height_ref", 0.0))) / span, 0.0, 1.0)
	return lerpf(float(p.get("height_min", 1.0)), float(p.get("height_max", 1.0)), t)


func biome_factor() -> float:
	var env: Node = world.environment if world != null else null
	if env == null or not env.has_method("get_biome_id"):
		return 1.0
	var biome := str(env.call("get_biome_id", global_position.x, global_position.z))
	return float((machine_def.params.get("biome_mult", {}) as Dictionary).get(biome, 1.0))


func gust_factor() -> float:
	var cfg := world.power.config
	var period := maxf(1.0, float(machine_def.params.get("gust_period", 45.0)))
	var phase := fposmod(_wind_time / period + float(entity_id) * PHASE_SPREAD, 1.0)
	var shape := cfg.wind_gust_curve.sample(phase) if cfg.wind_gust_curve != null else 1.0
	return lerpf(cfg.wind_gust_min, cfg.wind_gust_max, shape)


func storm_factor() -> float:
	if world.time_service == null or not world.time_service.is_storm():
		return 1.0
	return float(machine_def.params.get("storm_mult", 1.0))


## Local weather: a dust gale drives the rotor, spore fog hangs in still air.
func weather_factor() -> float:
	return world.time_service.weather.wind_power_at(global_position) if world.time_service != null else 1.0


## Wind strength at this turbine right now (1 = rated output).
func wind_factor() -> float:
	return height_factor() * biome_factor() * gust_factor() * storm_factor() * weather_factor()


func get_power_output() -> float:
	return machine_def.power * wind_factor() if machine_def != null else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return output_now > 0.0


func pre_tick(delta: float) -> void:
	_wind_time += delta


func machine_tick(_delta: float) -> void:
	set_status("Wind %d%%  (%d W)" % [roundi(wind_factor() * PERCENT), roundi(output_now)])


func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["wind_time"] = _wind_time
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	_wind_time = float(data.get("wind_time", 0.0))
