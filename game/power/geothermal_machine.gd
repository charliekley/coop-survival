class_name GeothermalMachine
extends Machine
## Geothermal tap: big steady output (MachineDef.power) while it stands on a thermal vent
## (params.vent_radius; MachinePlacement.is_on_vent). Placement is refused away from vents.

var _on_vent: bool = false
var _check_timer: float = 0.0


func get_power_output() -> float:
	return machine_def.power if machine_def != null and _on_vent else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return output_now > 0.0


func pre_tick(delta: float) -> void:
	_check_timer -= delta
	if _check_timer <= 0.0:
		_check_timer = world.power.config.rescan_interval
		_on_vent = MachinePlacement.is_on_vent(world, global_position, float(machine_def.params.get("vent_radius", 0.0)))


func machine_tick(_delta: float) -> void:
	set_status("Tapping the vent (%d W)" % roundi(output_now) if _on_vent else "No thermal vent here")
