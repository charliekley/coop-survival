class_name VehicleMotor
extends RefCounted
## Moves one vehicle: kinematic, no rigid bodies (docs/design/VEHICLES.md "Handling"). Runs on whoever owns the
## motion: the driver's client, or the host for a vehicle nobody drives. Deterministic enough to test on its own.

const SUBSTEP := 1.0 / 60.0
const MAX_DELTA := 0.12
const GRAVITY := 12.0
const MAX_FALL := 38.0
const SLIDE_PASSES := 3
## Ground samples are trusted this far above or below the wheels when judging the slope.
const SLOPE_REACH := 2.5
## Gap (m) the suspension closes before the vehicle counts as airborne, plus a share of its speed.
const STICK := 0.16
const STICK_PER_SPEED := 0.012
const TILT_RATE := 9.0
const AIR_CONTROL := 0.25
const UPHILL_STOP := 40.0
const PUSH_OUT := 2.5
const UNDER_BELLY := 0.8
## Gap (m) kept to whatever stopped the hull.
const SKIN := 0.01
const HOLD_SPEED := 0.35
const GRAVITY_ASSIST := 0.25
const NUDGE_SECONDS := 1.0
const NUDGE_SLOWDOWN := 0.8
const OVERSPEED_DRAG := 6.0
const STEER_DEADZONE := 0.02
const SPEED_LIMIT := 45.0

var tuning: VehicleTuning
var probe: VehicleProbe
## Vehicles stay this far (m) from the edge of the ground.
var map_margin: float = 24.0

var position: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var velocity: Vector3 = Vector3.ZERO
var up: Vector3 = Vector3.UP
var steer: float = 0.0
var grounded: bool = false
var slope: float = 0.0
var grip: float = 1.0
## Wheel contact heights: front left, front right, rear left, rear right.
var wheel_ground: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0])

## Inputs for the next step.
var throttle: float = 0.0
var turn: float = 0.0
var boost: bool = false
var brake: bool = false
## Limp mode: flat battery or wrecked hull.
var limp: bool = false

## Hardest hit since take_impact(), metres driven since take_distance(), animals nudged since take_nudged().
var _impact: float = 0.0
var _distance: float = 0.0
var _nudged: Array[int] = []
var _normal: Vector3 = Vector3.UP
var _follow_vy: float = 0.0


func _init(p_tuning: VehicleTuning, p_probe: VehicleProbe) -> void:
	tuning = p_tuning
	probe = p_probe


func place(at: Vector3, p_yaw: float) -> void:
	position = at
	yaw = p_yaw
	velocity = Vector3.ZERO
	steer = 0.0
	clear_input()
	_sample()
	up = _tilt_target()
	_follow_vy = 0.0


func clear_input() -> void:
	throttle = 0.0
	turn = 0.0
	boost = false
	brake = false


func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func right() -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))


func get_basis() -> Basis:
	return basis_for(yaw, up)


static func basis_for(p_yaw: float, p_up: Vector3) -> Basis:
	var f := Vector3(-sin(p_yaw), 0.0, -cos(p_yaw))
	var z := -(f - p_up * f.dot(p_up))
	if z.length_squared() < 0.0001:
		return Basis(Vector3.UP, p_yaw)
	z = z.normalized()
	return Basis(p_up.cross(z), p_up, z)


func get_transform() -> Transform3D:
	return Transform3D(get_basis(), position)


func forward_speed() -> float:
	return velocity.dot(forward())


func ground_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_settled() -> bool:
	return grounded and velocity.length() < HOLD_SPEED and absf(steer) < STEER_DEADZONE


func take_impact() -> float:
	var v := _impact
	_impact = 0.0
	return v


func take_distance() -> float:
	var v := _distance
	_distance = 0.0
	return v


func take_nudged() -> Array[int]:
	if _nudged.is_empty():
		return _nudged
	var v := _nudged.duplicate()
	_nudged.clear()
	return v


func step(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var left := minf(delta, MAX_DELTA)
	probe.tick_passing(left)
	var count := ceili(left / SUBSTEP - 0.001)
	for i in count:
		_substep(left / count)
	_keep_sane()


func _substep(dt: float) -> void:
	_steer(dt)
	_drive(dt)
	var before := position
	_move(Vector3(velocity.x, 0.0, velocity.z) * dt)
	_keep_on_map()
	_distance += Vector2(position.x - before.x, position.z - before.z).length()
	_sample()
	_fall(dt)
	if grounded:
		up = up.lerp(_tilt_target(), 1.0 - exp(-TILT_RATE * dt)).normalized()


func _steer(dt: float) -> void:
	steer = move_toward(steer, clampf(turn, -1.0, 1.0), tuning.steer_speed * dt)
	if absf(steer) < STEER_DEADZONE:
		return
	var v := forward_speed()
	var share := clampf(absf(v) / maxf(tuning.top_speed, 0.1), 0.0, 1.0)
	var rate := minf(absf(v) / tuning.turn_radius, lerpf(tuning.turn_rate_slow, tuning.turn_rate_fast, share))
	if v < -0.1:
		rate = -rate
	if absf(v) < tuning.turn_radius * tuning.pivot_rate:
		rate = tuning.pivot_rate * (-1.0 if throttle < 0.0 else 1.0)
	if not grounded:
		rate *= AIR_CONTROL
	var wanted := wrapf(yaw - steer * rate * dt, -PI, PI)
	# Never turn a corner of the hull into a wall.
	if probe.hull_blocked(_hull_at(position, wanted)) and not probe.hull_blocked(_hull_at(position, yaw)):
		steer = 0.0
		return
	yaw = wanted


func _hull_at(at: Vector3, p_yaw: float) -> Transform3D:
	var b := basis_for(p_yaw, up)
	return Transform3D(b, at + b.y * (tuning.clearance + tuning.hull_size.y * 0.5))


func _drive(dt: float) -> void:
	if not grounded:
		return
	var f := forward()
	var r := right()
	var vf := velocity.dot(f)
	var vl := velocity.dot(r)
	var down := Vector3(_normal.x, 0.0, _normal.z)
	var steep := down.length()
	if steep > 0.001:
		down /= steep
	var push := clampf(throttle, -1.0, 1.0)
	var top := tuning.top_speed
	if boost and tuning.boost_speed > 0.0 and push > 0.0:
		top = tuning.boost_speed
	if limp:
		top = tuning.limp_speed
	var climbing := maxf(0.0, -down.dot(f) * signf(push)) * steep / maxf(sin(tuning.no_grip_angle()), 0.1)
	top *= 1.0 - tuning.climb_slowdown * clampf(climbing, 0.0, 1.0)
	var target := push * (top if push >= 0.0 else minf(tuning.reverse_speed, top))
	if brake:
		vf = move_toward(vf, 0.0, tuning.brake_deceleration * 0.7 * grip * dt)
	elif absf(push) < 0.05:
		vf = move_toward(vf, 0.0, tuning.coast_deceleration * grip * dt)
	elif vf * push < 0.0 and absf(vf) > HOLD_SPEED:
		vf = move_toward(vf, 0.0, tuning.brake_deceleration * grip * dt)
	elif absf(vf) > absf(target):
		vf = move_toward(vf, target, OVERSPEED_DRAG * grip * dt)
	else:
		vf = move_toward(vf, target, tuning.acceleration * grip * dt)
	vl *= exp(-(tuning.side_grip_braking if brake else tuning.side_grip) * grip * dt)
	velocity.x = f.x * vf + r.x * vl
	velocity.z = f.z * vf + r.z * vl
	var speed := ground_speed()
	# With full grip a parked vehicle holds on a hill; losing grip hands it to gravity.
	var loose := 1.0 - grip
	if absf(push) >= 0.05 or speed > HOLD_SPEED:
		loose = maxf(loose, GRAVITY_ASSIST * (0.0 if absf(push) < 0.05 else 1.0))
	if loose > 0.0:
		velocity += down * GRAVITY * steep * _normal.y * loose * dt
	if grip <= 0.0:
		var climb := -(velocity.x * down.x + velocity.z * down.z)
		if climb > 0.0:
			velocity += down * minf(climb, UPHILL_STOP * dt + climb * clampf((slope - tuning.no_grip_angle()) * 4.0, 0.0, 1.0))
	elif speed < HOLD_SPEED and absf(push) < 0.05 and loose <= 0.05:
		velocity.x = 0.0
		velocity.z = 0.0


## Sweeps the hull along `motion`, sliding along whatever stops it.
func _move(motion: Vector3) -> void:
	for i in SLIDE_PASSES:
		if motion.length_squared() < 0.0000001:
			return
		var at := _hull_at(position, yaw)
		var hit := probe.sweep(at, motion)
		if hit.is_empty():
			position += motion
			return
		var creature := hit["collider"] as Creature
		if creature != null and creature.def != null and creature.def.max_health <= tuning.nudge_health:
			probe.pass_through(hit["rid"], NUDGE_SECONDS)
			_nudged.append(creature.entity_id)
			velocity.x *= NUDGE_SLOWDOWN
			velocity.z *= NUDGE_SLOWDOWN
			continue
		var n: Vector3 = hit["normal"]
		if bool(hit["inside"]) and n.y > UNDER_BELLY:
			position += motion   # something low under the floor: roll over it
			return
		n.y = 0.0
		if n.length_squared() < 0.01:
			n = -motion
		n = n.normalized()
		if bool(hit["inside"]):
			# Already overlapping: ease out along the surface and allow only motion that leaves.
			position += n * PUSH_OUT * SUBSTEP
			if motion.dot(n) > 0.0:
				position += motion
				return
		else:
			position += motion * maxf(0.0, float(hit["fraction"]) - SKIN / motion.length())
			motion *= 1.0 - float(hit["fraction"])
		var into := -(velocity.x * n.x + velocity.z * n.z)
		if into > 0.0:
			_impact = maxf(_impact, into)
			velocity += n * into
		motion -= n * minf(0.0, motion.dot(n))


func _keep_on_map() -> void:
	var limit := probe.half_map - map_margin
	if absf(position.x) > limit:
		position.x = clampf(position.x, -limit, limit)
		if velocity.x * signf(position.x) > 0.0:
			velocity.x = 0.0
	if absf(position.z) > limit:
		position.z = clampf(position.z, -limit, limit)
		if velocity.z * signf(position.z) > 0.0:
			velocity.z = 0.0


## Ground under the four wheels: the resting height, the slope and the grip it gives.
func _sample() -> void:
	var f := forward() * tuning.wheelbase * 0.5
	var r := right() * tuning.track * 0.5
	var from := position.y + tuning.step_height
	var spots: Array[Vector3] = [position + f - r, position + f + r, position - f - r, position - f + r]
	for i in 4:
		wheel_ground[i] = probe.ground_at(spots[i].x, spots[i].z, from)
	var h := wheel_ground
	var lo := position.y - SLOPE_REACH
	var hi := position.y + SLOPE_REACH
	var fl := clampf(h[0], lo, hi)
	var fr := clampf(h[1], lo, hi)
	var rl := clampf(h[2], lo, hi)
	var rr := clampf(h[3], lo, hi)
	var along := (fl + fr - rl - rr) * 0.5 / tuning.wheelbase
	var across := (fr + rr - fl - rl) * 0.5 / tuning.track
	_normal = (Vector3.UP - forward() * along - right() * across).normalized()
	slope = acos(clampf(_normal.y, -1.0, 1.0))
	grip = 1.0 - smoothstep(tuning.full_grip_angle(), tuning.no_grip_angle(), slope)


## Where the wheels hold the body. A sudden ledge lifts it by at most a step.
func _rest_height() -> float:
	var top := position.y + tuning.step_height
	var sum := 0.0
	for h: float in wheel_ground:
		sum += minf(h, top)
	return maxf(sum * 0.25, probe.terrain_height(position.x, position.z) - VehicleProbe.GRID_SLACK)


func _fall(dt: float) -> void:
	var rest := _rest_height()
	var follow := clampf(-(_normal.x * velocity.x + _normal.z * velocity.z) / maxf(_normal.y, 0.2), -MAX_FALL, MAX_FALL * 0.4)
	if grounded:
		var ahead := position.y + _follow_vy * dt
		if ahead - rest <= STICK + STICK_PER_SPEED * ground_speed():
			position.y = rest
			velocity.y = follow
			_follow_vy = follow
			return
		grounded = false
		velocity.y = _follow_vy
	velocity.y = maxf(velocity.y - GRAVITY * dt, -MAX_FALL)
	position.y += velocity.y * dt
	if position.y <= rest:
		_impact = maxf(_impact, (follow - velocity.y) * 0.6)
		position.y = rest
		velocity.y = follow
		_follow_vy = follow
		grounded = true


## The body leans with the ground, but never further than it can climb.
func _tilt_target() -> Vector3:
	var angle := minf(slope, tuning.no_grip_angle())
	var side := Vector2(_normal.x, _normal.z)
	if side.length_squared() < 0.000001:
		return Vector3.UP
	side = side.normalized() * sin(angle)
	return Vector3(side.x, cos(angle), side.y)


func _keep_sane() -> void:
	if not velocity.is_finite():
		velocity = Vector3.ZERO
	velocity = velocity.limit_length(SPEED_LIMIT)
	if not up.is_finite() or up.y < 0.2:
		up = Vector3.UP
	if not is_finite(yaw):
		yaw = 0.0
	if not position.is_finite():
		position = Vector3(0.0, probe.terrain_height(0.0, 0.0), 0.0)
	var floor_y := probe.terrain_height(position.x, position.z)
	if position.y < floor_y - VehicleProbe.GRID_SLACK:
		position.y = floor_y
		velocity.y = 0.0
