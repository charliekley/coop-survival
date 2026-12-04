extends GutTest
## Player without a world: stamina, crouch, headless safety.

var player: Player


func before_each() -> void:
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate()
	add_child_autofree(player)
	await wait_physics_frames(1)


func test_player_builds_headless() -> void:
	assert_not_null(player.get_node_or_null("Body/Backpack"))
	assert_not_null(player.name_tag)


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
