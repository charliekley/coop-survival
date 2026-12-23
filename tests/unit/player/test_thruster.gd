extends NetTest
## Thruster pack: equipped (suit slot) it lets the player rise while holding Jump in the air, drains
## stamina, caps the climb rate and replicates the flame state to other peers.

const KEY := "local:host"
const STEP := 0.1
const LIFT := 30.0


func _airborne_player(host: Session) -> Player:
	var p := host.world.get_local_player()
	p.set_physics_process(false)
	p.global_position += Vector3(0, LIFT, 0)
	p.velocity = Vector3.ZERO
	return p


func _equip_pack(host: Session) -> void:
	var inv := host.world.inventory
	inv.server_give(KEY, "thruster_pack", 1)
	var slot := -1
	var pinv := inv.get_player_inventory(KEY)
	for i in pinv.size():
		if not pinv.get_slot(i).is_empty() and str(pinv.get_slot(i)["id"]) == "thruster_pack":
			slot = i
	assert_true(inv.server_equip(KEY, slot), "pack equips into the suit slot")


func test_without_pack_holding_jump_just_falls() -> void:
	var host := await start_host({}, KEY, true)
	var p := _airborne_player(host)
	assert_eq(p.get_thrust(), 0.0)
	for i in 5:
		p.move_with_input(Vector2.ZERO, false, false, STEP, false, true)
	assert_lt(p.velocity.y, 0.0, "falling")
	assert_false(p.thrusting)


func test_pack_lifts_caps_and_drains_stamina() -> void:
	var host := await start_host({}, KEY, true)
	_equip_pack(host)
	var p := _airborne_player(host)
	assert_gt(p.get_thrust(), 0.0)
	var start_stamina := p.stamina
	for i in 10:
		p.move_with_input(Vector2.ZERO, false, false, STEP, false, true)
	assert_true(p.thrusting)
	assert_gt(p.velocity.y, 0.0, "rising")
	assert_lte(p.velocity.y, p.thrust_max_rise_speed + 0.001, "climb rate capped")
	assert_lt(p.stamina, start_stamina, "costs stamina")
	# Run out of stamina: the pack cuts out.
	var guard := 0
	while p.stamina > 0.0 and guard < 200:
		p.move_with_input(Vector2.ZERO, false, false, STEP, false, true)
		guard += 1
	p.move_with_input(Vector2.ZERO, false, false, STEP, false, true)
	assert_false(p.thrusting, "no thrust when exhausted")


func test_thrust_flame_replicates_to_client() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var cp := client.world.get_local_player()
	cp.set_physics_process(false)  # the movement loop would reset it every frame
	cp.thrusting = true
	var host_view := host.world.players.get_player_by_key(cp.player_key)
	var ok := await eventually(func() -> bool: return host_view != null and host_view.thrusting, 5.0)
	assert_true(ok, "host sees the client's thruster firing")
