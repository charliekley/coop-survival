class_name ChargerMachine
extends BatteryMachine
## Power cell charger: a battery bank made of the power cells in its slots. Every cell (charged
## "power_cell" or "power_cell_empty") adds params.cell_energy (watt-seconds) of capacity; network
## surplus charges it, a shortfall drains it (PowerService balances it like any battery). Whole cells
## flip between empty and charged as the stored energy crosses each cell's worth, so a charged cell can
## be carried to another base and plugged in there. Stored energy lives in `fuel_left` (saved, synced);
## `progress` is the charge fraction for the UI.

const CHARGED := "power_cell"
const EMPTY := "power_cell_empty"

## Charged cells counted at the last reconcile (-1 = not yet: derive from the slots).
var _charged: int = -1


func get_cell_energy() -> float:
	return maxf(1.0, float(machine_def.params.get("cell_energy", 1.0))) if machine_def else 1.0


func _counts() -> Vector2i:
	var inv := _inv(get_input_inventory_id())
	if inv == null:
		return Vector2i.ZERO
	return Vector2i(inv.count_of(CHARGED), inv.count_of(EMPTY))


func get_capacity() -> float:
	var c := _counts()
	return maxf(1.0, float(c.x + c.y) * get_cell_energy())


func get_stored() -> float:
	return fuel_left


func charge(available_w: float, delta: float) -> float:
	if delta <= 0.0 or _counts() == Vector2i.ZERO:
		return 0.0
	var w := maxf(0.0, minf(minf(available_w, get_max_rate()), (get_capacity() - fuel_left) / delta))
	fuel_left = minf(get_capacity(), fuel_left + w * delta)
	demand_now = w
	return w


func discharge(w: float, delta: float) -> void:
	fuel_left = maxf(0.0, fuel_left - w * delta)
	output_now = w


func compute_powered(_network_satisfied: bool) -> bool:
	return fuel_left > 0.0


## Server: keep stored energy and the charged/empty split consistent with the slots (cells taken out
## or put in by players take or bring their charge).
func pre_tick(_delta: float) -> void:
	var c := _counts()
	var e := get_cell_energy()
	if _charged < 0:
		_charged = c.x
		fuel_left = clampf(fuel_left, float(c.x) * e, float(c.x + c.y) * e)
	var partial := clampf(fuel_left - float(_charged) * e, 0.0, e)
	if c.x == c.x + c.y:
		partial = 0.0
	_charged = c.x
	fuel_left = float(c.x) * e + partial
	progress = fuel_left / get_capacity() if c != Vector2i.ZERO else 0.0


func machine_tick(delta: float) -> void:
	var c := _counts()
	var e := get_cell_energy()
	var want := clampi(floori(fuel_left / e + 0.0001), 0, c.x + c.y)
	var inv := _inv(get_input_inventory_id())
	if inv != null and want != c.x:
		if want > c.x:
			var n := inv.remove(EMPTY, want - c.x)
			inv.add(CHARGED, n)
		else:
			var n := inv.remove(CHARGED, c.x - want)
			inv.add(EMPTY, n)
		world.inventory.server_changed(inv.inventory_id)
	_charged = inv.count_of(CHARGED) if inv != null else 0
	progress = fuel_left / get_capacity() if c != Vector2i.ZERO else 0.0
	if c == Vector2i.ZERO:
		set_status("Insert power cells")
		return
	super.machine_tick(delta)
	set_status("%s  ·  %d/%d cells charged" % [status_text, _charged, c.x + c.y])


func link_input_for(item_id: String) -> String:
	if item_id != CHARGED and item_id != EMPTY:
		return ""
	return super.link_input_for(item_id)


func link_output_id() -> String:
	return ""
