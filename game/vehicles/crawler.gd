class_name Crawler
extends Vehicle
## The Mule: a slow six-wheeled field station with a walk-in cabin. Sealed air and shelter while the battery
## lasts, four seats, a bunk (respawn, sleep), a fabricator that draws on its own storage, and a solar roof.
## People walk around in it only while it stands still: it does not roll while anyone inside is on their feet
## (can_move), and a passenger who sat down can only get up once it has stopped.

const HATCH_HINGE := Vector3(0.0, 0.98, 3.28)
const HATCH_LENGTH := 1.95
const HATCH_THICKNESS := 0.08
const RAMP_MIN := 0.08
const RAMP_MAX := 0.72
const CROWD_CHECK_S := 0.15
const NIGHT_ONLY := "You can only sleep at night."

## Standing room of the cabin in vehicle space (feet), a little generous at the door.
@export var cabin: AABB = AABB(Vector3(-1.42, 0.55, -2.4), Vector3(2.84, 2.5, 5.65))
## Feet of somebody who has just come through the hatch, facing forward.
@export var door_spot: Vector3 = Vector3(0.0, 1.05, 2.4)
## Feet beside the bunk, and in front of each seat.
@export var bunk_spot: Vector3 = Vector3(0.05, 1.05, 1.9)
@export var seat_spots: PackedVector3Array = PackedVector3Array([
	Vector3(0, 1.05, -0.62), Vector3(0.05, 1.05, -0.1), Vector3(-0.25, 1.05, 0.52), Vector3(-0.25, 1.05, 0.1)])
@export var print_bed: Vector3 = Vector3(0.98, 1.78, 0.5)

var ramp_angle: float = 0.0
var _crowd: bool = false
var _crowd_wait: float = 0.0
var _ramp: CollisionShape3D
var _hatch: CollisionShape3D
var _was_parked: bool = false
var _ramp_at: Transform3D = Transform3D(Basis.IDENTITY, Vector3.INF)


func _ready() -> void:
	_ramp = get_node("Ramp") as CollisionShape3D
	_hatch = get_node("Hatch") as CollisionShape3D
	super._ready()
	var bed := FabricationPrint.new()
	bed.name = "PrintBed"
	bed.position = print_bed
	add_child(bed)
	_set_hatch(true)


func _make_visual() -> VehicleVisual:
	return CrawlerVisual.new()


func _hook_part(part: Interactable) -> void:
	if part is VehicleSeatInteractable:
		return
	match str(part.get_parent().name):
		"Bunk":
			part.interacted.connect(_on_bunk_used)
		"Fabricator":
			part.interacted.connect(_on_fabricator_used)
		"Door":
			part.interacted.connect(_on_door_used)
		_:
			part.interacted.connect(_on_panel_used)


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	for part: Node in find_children("*", "Node", true, false):
		if part is VehicleSeatInteractable:
			(part as VehicleSeatInteractable).vehicle = self


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if world == null:
		return
	_crowd_wait -= delta
	if _crowd_wait <= 0.0:
		_crowd_wait = CROWD_CHECK_S
		_crowd = has_standing()
	if parked != _was_parked or (parked and not _ramp_at.origin.is_equal_approx(global_position)):
		_set_hatch(parked)


# --- Cabin ----------------------------------------------------------------------------------------

func is_inside(pos: Vector3) -> bool:
	return pos.is_finite() and cabin.has_point(to_local(pos))


## Somebody is on their feet in the cabin.
func has_standing() -> bool:
	for p: Player in world.players.get_all_players():
		if is_instance_valid(p) and not p.is_riding() and is_inside(p.global_position):
			return true
	return false


func can_move() -> bool:
	return not _crowd


func hold_reason() -> String:
	return "Someone is still standing" if _crowd else ""


## Only the wheel matters: passengers may stay in their seats while it is parked.
func is_left() -> bool:
	return get_driver() == ""


func get_cabin_exit(seat: int) -> Vector3:
	return global_transform * seat_spots[clampi(seat, 0, seat_spots.size() - 1)]


func get_door_spot() -> Vector3:
	return global_transform * door_spot


## Where SurvivalService brings back somebody whose bunk this is.
func get_respawn_point() -> Vector3:
	return global_transform * bunk_spot


func provides_shelter_at(pos: Vector3) -> bool:
	return is_inside(pos)


func provides_air_at(pos: Vector3) -> bool:
	return progress > 0.0 and is_inside(pos)


## Server: roof sun in, life support out.
func machine_tick(delta: float) -> void:
	var sun := solar_watts()
	if sun > 0.0 and _charge < FULL:
		set_charge(_charge + sun * delta / get_capacity())
	if is_occupied() or _crowd:
		spend(tuning.cabin_watts * delta)
	super.machine_tick(delta)


func solar_watts() -> float:
	if world == null or world.time_service == null or machine_def == null:
		return 0.0
	var t := world.time_service.get_time_of_day() - world.power.config.solar_peak_time
	return float(machine_def.params.get("solar", 0.0)) * maxf(0.0, cos(t * TAU)) * world.time_service.get_solar_mult(global_position)


# --- Hatch ----------------------------------------------------------------------------------------

## Down as a ramp that meets the ground while parked, up as the door otherwise.
func _set_hatch(open: bool) -> void:
	_was_parked = parked
	_ramp_at = global_transform
	_hatch.disabled = open
	_ramp.disabled = not open
	if not open:
		return
	ramp_angle = deg_to_rad(30.0)
	if probe != null:
		var hinge := global_transform * HATCH_HINGE
		var back := global_basis.z
		var out := hinge + back * HATCH_LENGTH * cos(ramp_angle)
		var drop := hinge.y - probe.ground_at(out.x, out.z, hinge.y + 0.4)
		# Relative to the tilted floor, not to the horizon.
		ramp_angle = asin(clampf(drop / HATCH_LENGTH, -0.4, 0.95)) + asin(clampf(back.y, -0.9, 0.9))
	ramp_angle = clampf(ramp_angle, RAMP_MIN, RAMP_MAX)
	_ramp.transform = Transform3D(Basis.IDENTITY, HATCH_HINGE) * Transform3D(Basis(Vector3.RIGHT, ramp_angle), Vector3.ZERO) \
			* Transform3D(Basis.IDENTITY, Vector3(0.0, -HATCH_THICKNESS * 0.5, HATCH_LENGTH * 0.5))


# --- What E does inside (local) ---------------------------------------------------------------------

func _on_bunk_used(_player: Player) -> void:
	world.survival.request_set_respawn(entity_id)
	if world.time_service.is_night():
		world.time_service.request_sleep(entity_id)
	else:
		world.request_ui("message", {"text": NIGHT_ONLY})


func _on_fabricator_used(_player: Player) -> void:
	if progress <= 0.0:
		world.request_ui("message", {"text": "The battery is flat"})
		return
	world.request_ui("crafting", {"station": machine_def.station, "entity_id": entity_id})


func _on_door_used(_player: Player) -> void:
	world.power.vehicles.request_action(entity_id, VehicleService.ACTION_STEP)
