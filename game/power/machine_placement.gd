class_name MachinePlacement
extends RefCounted
## Placement rules for machines that only work in special places (BuildService.check_place asks).
## Geothermal taps (MachineDef.params.vent_radius > 0) need `environment.is_near_vent(pos, radius)`
## (the environment's vent API; without it they cannot be placed). Tests set world.power.vent_provider.

const VENT_RADIUS_PARAM := "vent_radius"
## Wide floors: ground within params.level_radius (m) may rise or fall at most params.level_step (m).
const LEVEL_RADIUS_PARAM := "level_radius"
const LEVEL_STEP_PARAM := "level_step"
const LEVEL_SAMPLES := 8


## "" if `piece` may stand at `xform`, else the reason shown on the ghost.
static func check(world: World, piece: BuildPieceDef, xform: Transform3D) -> String:
	if piece == null or piece.machine_id == "":
		return ""
	var m := Content.get_machine(piece.machine_id)
	if m == null:
		return ""
	var radius := float(m.params.get(VENT_RADIUS_PARAM, 0.0))
	if radius > 0.0 and not is_on_vent(world, xform.origin, radius):
		return "Must be built on a thermal vent"
	var span := float(m.params.get(LEVEL_RADIUS_PARAM, 0.0))
	if span > 0.0 and not is_level(world, xform.origin, span, float(m.params.get(LEVEL_STEP_PARAM, 1.0))):
		return "Needs flatter ground"
	return ""


static func is_level(world: World, pos: Vector3, radius: float, step: float) -> bool:
	if world == null:
		return true
	for i in LEVEL_SAMPLES:
		var a := TAU * float(i) / LEVEL_SAMPLES
		if absf(world.get_height(pos.x + cos(a) * radius, pos.z + sin(a) * radius) - pos.y) > step * 0.5:
			return false
	return true


static func is_on_vent(world: World, pos: Vector3, radius: float) -> bool:
	if world == null:
		return false
	if world.power != null and world.power.vent_provider.is_valid():
		return bool(world.power.vent_provider.call(pos, radius))
	var env: Node = world.environment
	return env != null and env.has_method("is_near_vent") and bool(env.call("is_near_vent", pos, radius))
