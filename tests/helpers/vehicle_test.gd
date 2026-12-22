class_name VehicleTest
extends NetTest
## Helpers for vehicle tests: place one, seat somebody, drive it by hand.

const GROUND_TOLERANCE := 1.3


## Places a vehicle on level ground near `at` and lets it settle. Returns it.
func place_vehicle(s: Session, piece: String, at: Vector3, owner_key: String = "local:host") -> Vehicle:
	var w := s.world
	at.y = w.get_height(at.x, at.z)
	var id := w.building.server_place(piece, Transform3D(Basis(), at), owner_key)
	var v := w.power.vehicles.get_vehicle(id)
	assert_not_null(v, "%s placed" % piece)
	await wait_physics_frames(4)
	return v


## A level, clear spot around `from`.
func clear_spot(v: Vehicle, from: Vector3) -> Vector3:
	return v.world.power.vehicles.find_spot(v, from, 0.0).origin


## A pose with `length` metres of open, gentle ground ahead, near `from`.
func open_run(v: Vehicle, from: Vector3, length: float) -> Transform3D:
	var svc := v.world.power.vehicles
	for ring in 12:
		for i in 8:
			var at := from + Vector3(sin(TAU * i / 8.0), 0, cos(TAU * i / 8.0)) * ring * 8.0
			for h in 8:
				var yaw := TAU * h / 8.0
				var dir := Vector3(-sin(yaw), 0, -cos(yaw))
				var ok := true
				var d := 0.0
				while ok and d <= length:
					ok = svc._spot_at(v, at.x + dir.x * d, at.z + dir.z * d, yaw).origin.is_finite()
					d += 2.0
				if ok:
					return svc._spot_at(v, at.x, at.z, yaw)
	fail_test("no open run of %d m" % int(length))
	return v.global_transform


func put_player(s: Session, key: String, at: Vector3) -> void:
	for w: Session in sessions:
		var p := w.world.players.get_player_by_key(key) if w.world != null else null
		if p != null:
			p.global_position = at
	assert_not_null(s.world.players.get_player_by_key(key))


## What must hold for every vehicle at every moment.
func problem(v: Vehicle) -> String:
	var p := v.motor.position if v.owns_motion() else v.net_pos
	if not p.is_finite() or not v.motor.velocity.is_finite() or not v.global_transform.is_finite():
		return "invalid numbers"
	var limit := v.probe.half_map - v.motor.map_margin + 0.01
	if absf(p.x) > limit or absf(p.z) > limit:
		return "outside the map at %s" % p
	if p.y < v.probe.terrain_height(p.x, p.z) - GROUND_TOLERANCE:
		return "under the ground at %s" % p
	if v.motor.velocity.length() > VehicleMotor.SPEED_LIMIT + 0.1:
		return "too fast: %s" % v.motor.velocity
	return ""
