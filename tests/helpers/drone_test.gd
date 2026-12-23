class_name DroneTest
extends NetTest
## Helpers for recon drone tests: hand one out, launch it, fly it by hand.

const KEY := "local:host"


## Open, level ground near the pod, well away from wrecks.
func open_spot(s: Session) -> Vector3:
	var env := s.world.environment
	var from := env.get_spawn_point()
	for ring in range(3, 14):
		for i in 12:
			var at := from + Vector3(sin(TAU * i / 12.0), 0, cos(TAU * i / 12.0)) * ring * 8.0
			if env.get_normal_y(at.x, at.z) > 0.97 and env.cave_depth(at.x, at.z) <= 0.0 and not env.is_near_vent(at, 20.0):
				at.y = env.get_height(at.x, at.z) + 0.05
				var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 12.0, at + Vector3.UP * 0.5, 5)
				if s.world.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
					return at
	fail_test("no open spot")
	return from


## Moves the player on their own peer; the host follows by replication.
func put_player(owner_session: Session, key: String, at: Vector3) -> void:
	var p := owner_session.world.players.get_player_by_key(key)
	p.velocity = Vector3.ZERO
	p.global_position = at


func give_drone(host: Session, key: String, charge: float = 1.0) -> int:
	host.world.inventory.server_give(key, DroneCharge.make_id(charge), 1)
	return drone_slot(host, key)


func drone_slot(s: Session, key: String) -> int:
	var inv := s.world.inventory.get_player_inventory(key)
	for i in inv.size():
		if DroneCharge.is_drone(str(inv.get_slot(i).get("id", ""))):
			return i
	return -1


func launch(host: Session, key: String = KEY, charge: float = 1.0) -> Drone:
	var slot := give_drone(host, key, charge)
	assert_eq(host.world.power.drones.server_launch(key, slot), "", "launched")
	var d := host.world.power.drones.flown_by(key)
	assert_not_null(d)
	if d != null:
		d.autopilot = true
	return d


## Lets a flown drone hold still at `at` (host pilot).
func hold_at(d: Drone, at: Vector3) -> void:
	d.motor.place(at, d.motor.yaw)
	d.steer(Vector3.ZERO)
	d._copy_motor()


## What must hold for every drone at every moment.
func problem(d: Drone) -> String:
	var p := d.net_pos
	if not p.is_finite() or not d.motor.velocity.is_finite() or not d.global_transform.is_finite():
		return "invalid numbers"
	var limit := d.probe.half_map - d.world.power.drones.config.map_margin + 0.6
	if absf(p.x) > limit or absf(p.z) > limit:
		return "outside the map at %s" % p
	if p.y < d.probe.terrain_height(p.x, p.z) - 0.6:
		return "under the ground at %s" % p
	return ""


## Items plus entities: a drone is always exactly one of the two.
func drones_of(s: Session, keys: Array[String]) -> int:
	var n := s.world.power.drones.get_drones().size()
	for key: String in keys:
		var inv := s.world.inventory.get_player_inventory(key)
		for i in inv.size():
			n += int(DroneCharge.is_drone(str(inv.get_slot(i).get("id", ""))))
	return n
