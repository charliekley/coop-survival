class_name DroneMotor
extends RefCounted
## How the Petrel moves: a kinematic body with drag, lift and a ceiling over the ground. Pure motion; who is
## allowed to fly it and what it costs is DroneService's business. The body itself never rolls or pitches.

const SUBSTEP := 1.0 / 30.0
const MAX_STEP := 0.25
const SLIDE_PASSES := 4
const SKIN := 0.02
const PUSH_OUT := 1.5
const SPEED_LIMIT := 40.0
const SLOPE_PROBE := 1.0
const FALL_LIMIT := 25.0

var config: DroneConfig
var probe: VehicleProbe
var position: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var velocity: Vector3 = Vector3.ZERO
## Inputs: x = right, y = up, z = forward (-1..1), in the direction of `yaw`.
var move: Vector3 = Vector3.ZERO
var boost: bool = false
## Air moving past it (m/s), added to where it goes.
var wind: Vector3 = Vector3.ZERO
var blocked: bool = false


func _init(p_config: DroneConfig, p_probe: VehicleProbe) -> void:
	config = p_config
	probe = p_probe


func place(pos: Vector3, p_yaw: float) -> void:
	position = pos
	yaw = p_yaw
	velocity = Vector3.ZERO


func clear_input() -> void:
	move = Vector3.ZERO
	boost = false


func altitude() -> float:
	return position.y - probe.terrain_height(position.x, position.z)


## One step under power.
func fly(delta: float) -> void:
	blocked = false
	var left := minf(delta, MAX_STEP)
	while left > 0.0001:
		var dt := minf(left, SUBSTEP)
		left -= dt
		var input := move.limit_length(1.0)
		var top := config.boost_speed if boost else config.cruise_speed
		var goal := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, -input.z) * top + wind
		goal.y = input.y * config.climb_speed
		var over := altitude() - config.ceiling
		if over > 0.0:
			goal.y = minf(goal.y, -minf(config.sink_speed, over * 2.0))
		velocity = velocity.lerp(goal, 1.0 - exp(-config.accel * dt)).limit_length(SPEED_LIMIT)
		_advance(dt)


## One step without lift (`powered` = a controlled descent). True once it touches something to lie on.
func drop(delta: float, powered: bool) -> bool:
	var left := minf(delta, MAX_STEP)
	while left > 0.0001:
		var dt := minf(left, SUBSTEP)
		left -= dt
		var drag := 1.0 - exp(-config.accel * dt * (1.0 if powered else 0.3))
		velocity.x = lerpf(velocity.x, 0.0, drag)
		velocity.z = lerpf(velocity.z, 0.0, drag)
		if powered:
			velocity.y = lerpf(velocity.y, -config.land_speed, drag)
		else:
			velocity.y = maxf(velocity.y - config.fall_gravity * dt, -FALL_LIMIT)
		var ground := probe.ground_at(position.x, position.z, position.y + 0.1)
		if position.y + velocity.y * dt <= ground + SKIN:
			position.y = maxf(ground, probe.terrain_height(position.x, position.z) - VehicleProbe.GRID_SLACK)
			velocity = Vector3.ZERO
			return true
		_advance(dt, 0.0)
	return false


func _advance(dt: float, clearance: float = -1.0) -> void:
	_sweep(velocity * dt)
	_keep_above_ground(dt, config.ground_clearance if clearance < 0.0 else clearance)
	var limit := probe.half_map - config.map_margin
	if absf(position.x) > limit:
		position.x = clampf(position.x, -limit, limit)
		velocity.x = 0.0
	if absf(position.z) > limit:
		position.z = clampf(position.z, -limit, limit)
		velocity.z = 0.0


## Slides the hull along whatever is in the way (the ground itself is handled by _keep_above_ground).
func _sweep(motion: Vector3) -> void:
	for i in SLIDE_PASSES:
		var length := motion.length()
		if length < 0.0001:
			return
		var hit := probe.sweep(Transform3D(Basis(Vector3.UP, yaw), position + Vector3.UP * config.hull_size.y * 0.5), motion)
		if hit.is_empty():
			position += motion
			return
		blocked = true
		var n: Vector3 = hit["normal"]
		n = n.normalized() if n.length_squared() > 0.01 else -motion / length
		if bool(hit["inside"]):
			position += n * PUSH_OUT * SUBSTEP
			if motion.dot(n) > 0.0:
				position += motion
				return
		else:
			position += motion * maxf(0.0, float(hit["fraction"]) - SKIN / length)
			motion *= 1.0 - float(hit["fraction"])
		velocity -= n * minf(0.0, velocity.dot(n))
		motion -= n * minf(0.0, motion.dot(n))


## The height grid is a hard floor: gentle rises lift the drone, steep ones turn it aside.
func _keep_above_ground(dt: float, clearance: float) -> void:
	var need := probe.terrain_height(position.x, position.z) + clearance - position.y
	if need <= 0.0:
		return
	if need > config.terrain_climb * dt:
		var x := position.x
		var z := position.z
		var downhill := Vector3(probe.terrain_height(x - SLOPE_PROBE, z) - probe.terrain_height(x + SLOPE_PROBE, z), 0.0,
			probe.terrain_height(x, z - SLOPE_PROBE) - probe.terrain_height(x, z + SLOPE_PROBE))
		if downhill.length_squared() > 0.0001:
			var n := downhill.normalized()
			var into := minf(0.0, velocity.dot(n))
			velocity -= n * into
			position -= n * into * dt   # give back the step it made into the slope
			blocked = true
	position.y = maxf(position.y, probe.terrain_height(position.x, position.z) + clearance)
	velocity.y = maxf(velocity.y, 0.0)
