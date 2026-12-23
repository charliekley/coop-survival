extends GutTest
## Player without a world: stamina, crouch, headless safety.

var player: Player


func before_each() -> void:
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate()
	add_child_autofree(player)
	await wait_physics_frames(1)


func test_player_builds_headless() -> void:
	assert_not_null(player.get_node_or_null("Body/Hand"))
	assert_not_null(player.name_tag)


func test_astronaut_model_builds_and_animates() -> void:
	var m := AstronautModel.new()
	add_child_autofree(m)
	m.setup("local:someone")
	assert_eq(m.suit_color_id, SuitPalette.DEFAULT_ID, "default accent colour")
	m.animate(PI * 0.5, 1.0, 0.3)
	assert_almost_eq(m.get_head_pitch(), 0.3 * m.head_pitch_share, 0.001, "head follows look pitch")
	var sk := m.get_skeleton()
	var head := sk.find_bone("Head")
	var tilted := sk.get_bone_global_pose(head).basis.y
	assert_gt(tilted.z, 0.05, "looking up tips the top of the helmet back (+Z)")


func test_held_item_models_exist_for_every_item() -> void:
	for id: String in Content.items:
		var n := HeldItemModels.build(Content.get_item(id))
		assert_gt(n.get_child_count(), 0, "%s has a held model" % id)
		n.free()


func test_sprint_drains_stamina_and_locks_when_empty() -> void:
	var start := player.stamina
	player.move_with_input(Vector2(0, -1), false, true, 0.5)
	assert_lt(player.stamina, start)
	var guard := 0
	while player.stamina > 0.0 and guard < 100:
		player.move_with_input(Vector2(0, -1), false, true, 0.5)
		guard += 1
	assert_eq(player.stamina, 0.0)
	# Exhausted: holding sprint does not drain further (and it is locked until recovered).
	player.move_with_input(Vector2(0, -1), false, true, 0.1)
	assert_eq(player.stamina, 0.0)


func test_stamina_regenerates_when_not_sprinting() -> void:
	player.stamina = 10.0
	for i in 20:
		player.move_with_input(Vector2.ZERO, false, false, 0.25)
	assert_gt(player.stamina, 10.0)


func test_crouch_resizes_collider() -> void:
	var cap := player.collision.shape as CapsuleShape3D
	player.move_with_input(Vector2.ZERO, false, false, 0.016, true)
	assert_true(player.crouching)
	assert_almost_eq(cap.height, player.crouch_collider_height, 0.001)
	player.move_with_input(Vector2.ZERO, false, false, 0.016, false)
	assert_false(player.crouching)
	assert_almost_eq(cap.height, player.stand_collider_height, 0.001)


func test_crouching_cannot_sprint() -> void:
	var start := player.stamina
	player.move_with_input(Vector2(0, -1), false, true, 0.5, true)
	assert_eq(player.stamina, start)


func test_landing_dips_the_view() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child_autofree(floor_body)
	player.global_position = Vector3(0, 4, 0)
	await wait_physics_frames(2)
	var guard := 0
	while not player.is_on_floor() and guard < 200:
		player.move_with_input(Vector2.ZERO, false, false, 1.0 / 60.0)
		guard += 1
	assert_true(player.is_on_floor(), "landed")
	assert_gt(player.get_land_dip(), 0.0, "a 4 m drop dips the camera")
	assert_lte(player.get_land_dip(), player.land_dip_max)


func test_fov_setting_reaches_the_camera() -> void:
	var old: Variant = Settings.get_value("fov")
	Settings.set_value("fov", 95.0)
	await wait_process_frames(240)
	assert_almost_eq(player.camera.fov, 95.0, 1.0, "camera follows the Field of view slider")
	Settings.set_value("fov", old)


func test_camera_motion_off_keeps_the_head_still() -> void:
	var old: Variant = Settings.get_value("camera_motion")
	Settings.set_value("camera_motion", false)
	player._bob = PI * 0.5
	player._bob_amount = 1.0
	player._land_dip = 0.1
	await wait_process_frames(2)
	assert_almost_eq(player.head.position.x, 0.0, 0.0001)
	assert_almost_eq(player.head.position.y, player._head_height, 0.0001)
	Settings.set_value("camera_motion", old)


func test_invert_y_flips_the_pitch() -> void:
	var old: Variant = Settings.get_value("invert_y")
	Settings.set_value("invert_y", false)
	player.head_pitch = 0.0
	player.apply_look(Vector2(0, 10))
	assert_lt(player.head_pitch, 0.0, "mouse down looks down")
	Settings.set_value("invert_y", true)
	player.head_pitch = 0.0
	player.apply_look(Vector2(0, 10))
	assert_gt(player.head_pitch, 0.0, "inverted: mouse down looks up")
	Settings.set_value("invert_y", old)


func test_jump_grace_and_buffer_are_single_use() -> void:
	assert_false(player._take_jump(true, false, 0.016))
	assert_true(player._take_jump(false, true, 0.06), "press just past the ledge")
	assert_false(player._take_jump(false, true, 0.016), "no double jump")
	assert_true(player._take_jump(true, false, 0.05), "early press carried to touchdown")
	assert_false(player._take_jump(true, false, 0.016))
	assert_false(player._take_jump(false, true, 0.2), "too late for grace")
	assert_false(player._take_jump(true, false, 0.2), "buffer expired")
	player.crouching = true
	assert_false(player._take_jump(true, true, 0.016))
	player.crouching = false
	assert_false(player._take_jump(true, false, 0.016), "crouch cancels buffering")
