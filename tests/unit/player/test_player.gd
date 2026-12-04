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
	assert_eq(m.suit_color, AstronautModel.color_for_key("local:someone"), "colour is stable per key")
	assert_gt(m.get_child_count(), 5, "suit parts built")
	m.animate(PI * 0.5, 1.0, 0.3)
	assert_almost_eq(m.get_helmet().rotation.x, 0.3, 0.001, "helmet follows look pitch")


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
