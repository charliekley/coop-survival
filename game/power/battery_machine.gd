class_name BatteryMachine
extends Machine
## Battery bank: soaks up a network's surplus and covers its shortfall (night, dust storms).
## params.capacity (watt-seconds) and params.max_rate (watts, both ways). The charge fraction is
## `progress` (replicated and saved). PowerService balances batteries after summing a network.

## The bars in the cell windows are scaled to the charge in steps this coarse (no work while nothing changed).
const CHARGE_STEPS := 100

var _shown_charge: int = -1

@onready var _charge_bars: Node3D = get_node_or_null(^"Charge") as Node3D


func _process(delta: float) -> void:
	super._process(delta)
	var step := roundi(progress * CHARGE_STEPS)
	if step == _shown_charge or _charge_bars == null:
		return
	_shown_charge = step
	_charge_bars.visible = step > 0
	_charge_bars.scale.y = maxf(1.0, float(step)) / CHARGE_STEPS


func get_capacity() -> float:
	return maxf(1.0, float(machine_def.params.get("capacity", 1.0))) if machine_def else 1.0


func get_max_rate() -> float:
	return float(machine_def.params.get("max_rate", 0.0)) if machine_def else 0.0


func get_stored() -> float:
	return progress * get_capacity()


## Server: take up to `available_w` for `delta` seconds. Returns the watts actually taken.
func charge(available_w: float, delta: float) -> float:
	if delta <= 0.0:
		return 0.0
	var w := minf(minf(available_w, get_max_rate()), (get_capacity() - get_stored()) / delta)
	w = maxf(0.0, w)
	progress = minf(1.0, progress + w * delta / get_capacity())
	demand_now = w
	return w


## Watts this battery could supply for `delta` seconds.
func max_discharge(delta: float) -> float:
	return 0.0 if delta <= 0.0 else minf(get_max_rate(), get_stored() / delta)


## Server: supply `w` watts for `delta` seconds.
func discharge(w: float, delta: float) -> void:
	progress = maxf(0.0, progress - w * delta / get_capacity())
	output_now = w


func compute_powered(_network_satisfied: bool) -> bool:
	return progress > 0.0


func machine_tick(_delta: float) -> void:
	var pct := roundi(progress * PERCENT)
	if output_now > 0.0:
		set_status("Charge %d%%  (supplying %d W)" % [pct, roundi(output_now)])
	elif demand_now > 0.0:
		set_status("Charge %d%%  (charging %d W)" % [pct, roundi(demand_now)])
	else:
		set_status("Charge %d%%" % pct)
