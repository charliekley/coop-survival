class_name VehicleSeatInteractable
extends Interactable
## The body of a vehicle: E takes the driver's seat, or the next free one.

var vehicle: Vehicle


func get_prompt(_player: Player) -> String:
	if vehicle == null or not is_instance_valid(vehicle) or vehicle.machine_def == null:
		return ""
	var title := vehicle.machine_def.display_name
	if vehicle.free_seat() < 0:
		return "%s (occupied)" % title
	return ("Drive %s" if vehicle.get_driver() == "" else "Ride in %s") % title
