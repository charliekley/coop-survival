class_name VehicleSeatInteractable
extends Interactable
## E takes a seat. On the body of a vehicle (seat -1): the driver's seat, or the next free one, from outside.
## Inside a cabin every chair has its own.

@export var seat: int = -1

var vehicle: Vehicle


func _init() -> void:
	interacted.connect(_on_used)


func get_prompt(player: Player) -> String:
	if vehicle == null or not is_instance_valid(vehicle) or vehicle.machine_def == null:
		return ""
	if seat >= 0:
		if seat >= vehicle.seats.size() or vehicle.seats[seat] != "" or not vehicle.is_inside(player.global_position):
			return ""
		return "Take the wheel" if seat == 0 else "Sit down"
	if vehicle.is_inside(player.global_position):
		return ""
	var title := vehicle.machine_def.display_name
	if vehicle.free_seat() < 0:
		return "%s (occupied)" % title
	return ("Drive %s" if vehicle.get_driver() == "" else "Ride in %s") % title


func _on_used(player: Player) -> void:
	if seat >= 0 and get_prompt(player) != "":
		vehicle.world.power.vehicles.request_seat(vehicle.entity_id, seat)
