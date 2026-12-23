extends NetTest
## Discoveries change places and animals for good: stages, saving, old saves, clients and late joiners.

const KEY := "local:host"


func _host(solo := true) -> Session:
	var host := await start_host({}, KEY, solo)
	host.world.creatures.ai_enabled = false
	host.world.time_service.paused = true
	return host


func _next_dawn(s: Session) -> void:
	s.world.time_service.day += 1
	s.world.story.changes.server_poll()


func _kill(s: Session, by: String) -> void:
	var w := s.world
	var id := w.creatures.server_spawn("lantern_grazer", w.environment.get_spawn_point() + Vector3(12, 0, 0))
	w.creatures.server_damage(id, 10000.0, by)
	w.creatures.server_remove(id)


func test_pool_wakes_in_two_steps() -> void:
	var host := await _host()
	var changes := host.world.story.changes
	changes.server_poll()
	assert_eq(changes.pool, WorldChanges.Stage.ASLEEP)
	host.world.story.server_grant_log(KEY, WorldChanges.POOL_LOG)
	changes.server_poll()
	assert_eq(changes.pool, WorldChanges.Stage.STIRRING)
	assert_false(changes.nest.is_finite())
	_next_dawn(host)
	assert_eq(changes.pool, WorldChanges.Stage.AWAKE)
	assert_true(changes.nest.is_finite())
	assert_true(host.world.creatures.territory_free(changes.nest), "level enough to nest")


func test_a_family_lives_by_the_pool() -> void:
	var host := await _host()
	var w := host.world
	var changes := w.story.changes
	w.story.server_grant_log(KEY, WorldChanges.POOL_LOG)
	changes.server_poll()
	_next_dawn(host)
	w.creatures.ai_enabled = true
	var p := w.players.get_player_by_key(KEY)
	p.global_position = changes.nest + Vector3(60, 0, 0)
	w.creatures.set_physics_process(false)
	changes.server_poll()
	var members := func() -> int:
		var n := 0
		for c: Node3D in w.creatures.get_creature_nodes():
			if (c as Creature).nest_slot >= 0 and CreatureAI.flat_dist((c as Creature).home, changes.nest) < 1.0:
				n += 1
		return n
	assert_eq(members.call(), changes.config.nest_size)
	changes.server_poll()
	assert_eq(members.call(), changes.config.nest_size, "only one family")
	for c: Node3D in w.creatures.get_creature_nodes():
		w.creatures.server_damage((c as Creature).entity_id, 10000.0, KEY)
	for c: Node3D in w.creatures.get_creature_nodes():
		w.creatures.server_remove((c as Creature).entity_id)
	await wait_process_frames(2)
	changes.server_poll()
	assert_eq(members.call(), 0, "a killed family is gone")
	_next_dawn(host)
	changes.server_poll()
	assert_eq(members.call(), 0)
	_next_dawn(host)
	assert_eq(members.call(), changes.config.nest_size, "others move in later")


func test_ring_gives_air_and_keeps_its_posts() -> void:
	var host := await _host()
	var w := host.world
	var changes := w.story.changes
	var middle := w.environment.get_poi("ruin_ring") + Vector3.UP
	var blocked := changes.post_position(0)
	w.building.server_place("storage_crate", Transform3D(Basis(), blocked), KEY)
	assert_false(changes.is_ring_air(middle))
	w.story.server_grant_log(KEY, WorldChanges.RING_LOG)
	changes.server_poll()
	assert_not_null(w.get_node("WorldChanges").find_child("ScalePost*", true, false))
	assert_eq(changes.posts & 1, 0, "never on top of a base")
	assert_ne(changes.posts & 2, 0)
	assert_ne(w.building._protected_space("storage_crate", Transform3D(Basis(), changes.post_position(1))), "")
	assert_false(changes.is_ring_air(middle))
	_next_dawn(host)
	assert_true(w.is_breathable(middle))
	assert_false(changes.is_ring_air(middle + Vector3(30, 0, 0)))
	# The flooded nursery takes both away again.
	w.story.route = StoryService.LIFT
	w.story.aftermath.server_poll()
	changes.server_poll()
	assert_eq([changes.pool, changes.ring], [WorldChanges.Stage.ASLEEP, WorldChanges.Stage.ASLEEP])
	assert_false(changes.is_ring_air(middle))
	assert_ne(changes.posts, 0, "the stones stay, still")


func test_herds_remember_hunting_and_forget() -> void:
	var host := await _host()
	var w := host.world
	var changes := w.story.changes
	var def := Content.get_creature("lantern_grazer")
	var calm := float(w.creatures.temper(def)["panic_range"])
	_kill(host, "")
	assert_eq(changes.hunted, 0.0, "predators do not count")
	for i in int(changes.config.wary_at):
		assert_false(changes.wary)
		_kill(host, KEY)
	assert_true(changes.wary)
	assert_gt(float(w.creatures.temper(def)["panic_range"]), calm)
	assert_true(w.story.wildlife().has("dark"))
	for i in 6:
		_next_dawn(host)
	assert_false(changes.wary)
	assert_eq(float(w.creatures.temper(def)["panic_range"]), calm)


func test_saves_and_saves_from_before() -> void:
	var host := await _host()
	var story := host.world.story
	var changes := story.changes
	story.server_grant_log(KEY, WorldChanges.POOL_LOG)
	story.server_grant_log(KEY, WorldChanges.RING_LOG)
	changes.server_poll()
	_next_dawn(host)
	changes.hunted = 6.0
	changes.server_poll()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(story.serialize()))
	var nest := changes.nest
	var posts := changes.posts
	story.deserialize({})
	assert_eq([changes.pool, changes.posts, changes.wary], [WorldChanges.Stage.ASLEEP, -1, false])
	assert_false(changes.nest.is_finite())
	story.deserialize(saved)
	assert_eq([changes.pool, changes.ring, changes.posts, changes.wary], [WorldChanges.Stage.AWAKE, WorldChanges.Stage.AWAKE, posts, true])
	assert_almost_eq(changes.nest, nest, Vector3.ONE * 0.01)
	saved.erase(StoryService.SAVE_CHANGES)
	story.deserialize(saved)
	assert_eq(changes.pool, WorldChanges.Stage.ASLEEP)
	changes.server_poll()
	assert_eq([changes.pool, changes.ring], [WorldChanges.Stage.STIRRING, WorldChanges.Stage.STIRRING], "old surveys count from now")


func test_client_and_late_joiner_see_the_same_changes() -> void:
	var host := await _host(false)
	var client := await join_client(host)
	var changes := host.world.story.changes
	# The client makes the discovery; it counts for everyone.
	host.world.story.server_grant_log(client_key(client), WorldChanges.RING_LOG)
	host.world.story.server_grant_log(client_key(client), WorldChanges.POOL_LOG)
	changes.server_poll()
	_next_dawn(host)
	for i in 6:
		_kill(host, client_key(client))
	var middle := host.world.environment.get_poi("ruin_ring") + Vector3.UP
	var same := func(s: Session) -> bool:
		var c := s.world.story.changes
		return c.ring == WorldChanges.Stage.AWAKE and c.pool == WorldChanges.Stage.AWAKE and c.wary and c.posts == changes.posts \
			and c.nest.distance_to(changes.nest) < 0.01 and s.world.is_breathable(middle) and s.world.story.wildlife().has("dark")
	assert_true(await eventually(func() -> bool: return same.call(client), 5.0))
	assert_not_null(client.world.get_node("WorldChanges").find_child("ScalePost*", true, false))
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return same.call(late), 5.0))
