extends GutTest
## The hour preview used by ShaderWarmup must leave the world exactly as it was.


func test_preview_does_not_move_the_clock() -> void:
	var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(1234)
	env.set_time_of_day(0.45)
	var day_glow := env.get_night_glow()
	env.preview_time(0.95)
	assert_almost_eq(env.time_of_day, 0.45, 0.0001, "only the look changes")
	assert_gt(env.get_night_glow(), day_glow, "night is showing")
	env.set_time_of_day(0.46)
	assert_gt(env.get_night_glow(), day_glow, "clock ticks wait until the preview ends")
	env.end_preview()
	assert_almost_eq(env.time_of_day, 0.46, 0.0001)
	assert_almost_eq(env.get_night_glow(), day_glow, 0.0001)


func test_views_exist_and_headless_worlds_skip() -> void:
	var env := (load("res://game/environment/environment.tscn") as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(1234)
	assert_gte(env.distinct_light_hours().size(), 3, "day, night and the overlap")
	assert_lt(env.distinct_light_hours().size(), 5)
	for view: String in ShaderWarmup.VIEWS:
		if view != ShaderWarmup.OWN_VIEW:
			assert_ne(env.get_poi(view), Vector3.ZERO, view)
	await ShaderWarmup.run(null)
	pass_test("no world: returns at once")
