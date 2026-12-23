extends NetTest
## The escape pod is where players respawn, so night predators must neither hunt nor leap into it.


func _hosted() -> World:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	host.world.creatures.attack_cooldown = 0.0
	host.world.time_service.set_time(0.0)
	return host.world


func test_cabin_is_shelter_but_the_ramp_is_not() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var pod := host.world.environment.get_pod_transform()
	for w: World in [host.world, client.world]:
		assert_true(w.is_sheltered(pod * Vector3(0, 0.1, 0)), "cabin floor")
		assert_true(w.is_sheltered(pod * Vector3(0, 0.1, 1.5)), "by the hatch, inside")
		assert_true(w.is_safe_from_creatures(pod * Vector3(0, 0.1, 0)))
		assert_false(w.is_sheltered(pod * Vector3(0, 0.1, 4.0)), "on the ramp")
		assert_false(w.is_sheltered(pod * Vector3(0, 4.0, 0)), "on the roof")


func test_stalker_leaves_a_player_in_the_pod_alone() -> void:
	var w := await _hosted()
	var pod := w.environment.get_pod_transform()
	w.get_local_player().teleport(pod * Vector3(0, 0.2, 0.9))
	await wait_physics_frames(3)
	var hits: Array = []
	w.creatures.creature_attacked.connect(func(_id: int, k: String, _a: float) -> void: hits.append(k))
	var outside := pod * Vector3(0, 0, 7.0)
	var c := w.creatures.get_creature(w.creatures.server_spawn("stalker", outside))
	var closest := INF
	for i in 300:
		if not is_instance_valid(c) or c.is_queued_for_deletion():
			break
		c.server_step(0.1)
		closest = minf(closest, CreatureAI.flat_dist(c.position, pod.origin))
	assert_eq(hits.size(), 0, "no bites through the hatch")
	assert_gt(closest, 2.3, "never came inside")


func test_leap_stops_at_a_wall() -> void:
	var w := await _hosted()
	var c := w.creatures.get_creature(w.creatures.server_spawn("stalker", Vector3(60, 0, 60)))
	await wait_physics_frames(2)
	assert_true(c.can_leap(Vector3.RIGHT, 1.5), "open ground")
	var wall := StaticBody3D.new()
	wall.collision_layer = 4
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(0.3, 6.0, 6.0)
	wall.add_child(shape)
	w.add_child(wall)
	wall.global_position = c.global_position + Vector3.RIGHT * 1.2
	await wait_physics_frames(2)
	assert_false(c.can_leap(Vector3.RIGHT, 1.5), "a wall in the way")
	assert_true(c.can_leap(Vector3.LEFT, 1.5), "the other way is free")


func test_backpack_lands_on_the_ground() -> void:
	var w := await _hosted()
	var key := w.local_player_key()
	w.inventory.server_give(key, "stone", 1)
	var at := Vector3(60, w.get_height(60, 60) + 6.0, 60)
	w.survival._drop_backpack(key, at)
	await wait_physics_frames(2)
	assert_almost_eq(w.survival.get_backpack_positions()[0].y, w.get_height(60, 60), 0.5, "not hanging in the air")
