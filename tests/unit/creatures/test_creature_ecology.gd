extends NetTest
## Host + client tests for the new creature layer: replication of the new kinds, the stalker's flashlight
## flinch and pack tactics, hunting prey, ambushers, swarms, the leviathan's stomp, biome/time spawning
## and herd persistence.

const FAR_POS := Vector3(60, 0, 60)
const NEW_CREATURES: Array[String] = ["lantern_grazer", "spire_mantis", "glimmer_swarm", "burrow_maw", "moss_leviathan"]
## Each biome's home POI (BiomeMap.HOME_POIS): always that biome.
const BIOME_POIS := {"meadow": "crash_site", "grove": "grove", "badlands": "ore_field", "barrens": "cave"}
const NOON: float = 0.5
const MIDNIGHT: float = 0.0


func _setup_pair() -> Array:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	host.world.creatures.attack_cooldown = 0.0
	var client := await join_client(host)
	return [host, client]


## Move the client's player to `pos` (facing `yaw`, flashlight on/off) and wait until the server sees it.
func _place_client(host: Session, client: Session, pos: Vector3, yaw: float = 0.0, flashlight: bool = false) -> Player:
	var key := client_key(client)
	var target := Vector3(pos.x, host.world.get_height(pos.x, pos.z) + 1.0, pos.z)
	var local := client.world.players.get_local_player()
	local.teleport(target)
	local.rotation.y = yaw
	local.flashlight_on = flashlight
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(key)
		return p != null and Vector2(p.global_position.x - target.x, p.global_position.z - target.z).length() < 1.5 \
			and absf(angle_difference(p.rotation.y, yaw)) < 0.05 and p.flashlight_on == flashlight)
	return host.world.players.get_player_by_key(key)


## Steps creatures together; returns {"states": {entity: {state: true}}, "anims": {...}}.
func _step_all(cs: Array, seconds: float, dt: float = 0.1) -> Dictionary:
	var out := {"states": {}, "anims": {}}
	var t := 0.0
	while t < seconds:
		for c: Creature in cs:
			if not is_instance_valid(c) or c.is_queued_for_deletion():
				continue
			c.server_step(dt)
			if not out["states"].has(c.entity_id):
				out["states"][c.entity_id] = {}
				out["anims"][c.entity_id] = {}
			out["states"][c.entity_id][c.state] = true
			out["anims"][c.entity_id][c.anim] = true
		t += dt
	return out


func _spawn(host: Session, id: String, pos: Vector3) -> Creature:
	return host.world.creatures.get_creature(host.world.creatures.server_spawn(id, pos))


func _hits(host: Session) -> Array:
	var hits: Array = []
	host.world.creatures.creature_attacked.connect(func(id: int, k: String, amount: float) -> void: hits.append([id, k, amount]))
	return hits


func test_new_creatures_replicate_to_client() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	await _place_client(host, client, FAR_POS)
	var ids := {}
	for i in NEW_CREATURES.size():
		var c := _spawn(host, NEW_CREATURES[i], FAR_POS + Vector3(15.0 + 12.0 * float(i), 0, 20))
		assert_not_null(c, NEW_CREATURES[i])
		ids[c.entity_id] = NEW_CREATURES[i]
	for id: int in ids:
		assert_true(await eventually(func() -> bool: return client.world.creatures.get_creature(id) != null), "client sees %s" % ids[id])
		var cc := client.world.creatures.get_creature(id)
		assert_eq(cc.def.id, ids[id])
		assert_not_null(cc.get_visuals().get_shape(), "%s has its placeholder on the client" % ids[id])
	var mantis_id: int = ids.keys()[NEW_CREATURES.find("spire_mantis")]
	var cm := client.world.creatures.get_creature(mantis_id)
	assert_true(await eventually(func() -> bool: return cm.anim == CreatureAI.Anim.HIDDEN), "the disguise replicates")
	await wait_physics_frames(2)
	assert_eq((cm.get_node("Interactable") as Interactable).use_prompt, "Mine", "a disguised mantis looks like a rock")


func test_stalker_flinches_from_a_flashlight() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(MIDNIGHT)
	# Facing +X (forward is -Z rotated by yaw) with the flashlight on.
	var player := await _place_client(host, client, FAR_POS, -PI * 0.5, true)
	assert_true(player.flashlight_on, "server sees the flashlight")
	var hits := _hits(host)
	var c := _spawn(host, "stalker", player.global_position + Vector3(12, 0, 0))
	var seen := _step_all([c], 3.0)
	assert_true(seen["states"][c.entity_id].has(CreatureAI.State.FLINCH), "flinched in the beam")
	assert_true(seen["anims"][c.entity_id].has(CreatureAI.Anim.FLINCH), "and shows it")
	assert_eq(hits.size(), 0, "no bite while you hold it in the light")
	# The same stalker with the light off creeps in and bites.
	await _place_client(host, client, FAR_POS, -PI * 0.5, false)
	_step_all([c], 15.0)
	assert_gt(hits.size(), 0, "lights off: it comes for you")


func test_stalker_pair_feints_and_flanks() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(MIDNIGHT)
	var key := client_key(client)
	var player := await _place_client(host, client, FAR_POS, 0.0)
	var pp := player.global_position
	var a := _spawn(host, "stalker", pp + Vector3(-2, 0, -13))
	var b := _spawn(host, "stalker", pp + Vector3(2, 0, -13))
	var feinter := a if a.entity_id < b.entity_id else b
	var flanker := b if feinter == a else a
	var hits := _hits(host)
	_step_all([a, b], 0.3)
	assert_eq(host.world.creatures.hunters_of(key).size(), 2, "both hunt the same player")
	_step_all([a, b], 6.5)
	var feint_angle := CreatureAI.angle_from_facing(pp, 0.0, feinter.position)
	var flank_angle := CreatureAI.angle_from_facing(pp, 0.0, flanker.position)
	assert_gt(flank_angle, deg_to_rad(65.0), "the flanker works round toward your back")
	assert_lt(feint_angle, flank_angle, "the feinter stays in front")
	for h: Array in hits:
		assert_ne(h[0], feinter.entity_id, "the feinter never bites while its partner is on you")


func test_stalker_hunts_grazers_and_grazers_flee() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(MIDNIGHT)
	await _place_client(host, client, FAR_POS)
	var spot := FAR_POS + Vector3(-70, 0, 0)
	var g := _spawn(host, "lantern_grazer", spot)
	var s := _spawn(host, "stalker", spot + Vector3(12, 0, 0))
	var d0 := CreatureAI.flat_dist(g.position, s.position)
	g.server_step(0.1)
	_step_all([g], 1.5)
	assert_eq(g.state, CreatureAI.State.FLEE, "the grazer bolts")
	assert_gt(CreatureAI.flat_dist(g.position, s.position), d0 + 3.0, "away from the stalker")
	var died: Array = []
	host.world.creatures.creature_died.connect(func(id: int, _cid: String) -> void: died.append(id))
	var hp0 := g.health
	_step_all([g, s], 20.0)
	assert_true(died.has(g.entity_id) or (is_instance_valid(g) and g.health < hp0), "the stalker caught it")


func test_spire_mantis_ambushes_only_close_players() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(NOON)
	var key := client_key(client)
	var player := await _place_client(host, client, FAR_POS)
	var hits := _hits(host)
	var far := _spawn(host, "spire_mantis", player.global_position + Vector3(12, 0, 0))
	_step_all([far], 3.0)
	assert_eq(far.state, CreatureAI.State.HIDDEN, "still a rock")
	assert_eq(hits.size(), 0)
	var near := _spawn(host, "spire_mantis", player.global_position + Vector3(0, 0, 4))
	var seen := _step_all([near], 2.0)
	assert_true(seen["states"][near.entity_id].has(CreatureAI.State.UNFOLD), "unfolds first (the tell)")
	assert_gt(hits.size(), 0, "then strikes")
	assert_eq(hits[0][1], key)
	assert_eq(hits[0][2], 22.0)


func test_burrow_maw_creeps_up_and_erupts() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(NOON)
	var player := await _place_client(host, client, FAR_POS)
	var hits := _hits(host)
	var m := _spawn(host, "burrow_maw", player.global_position + Vector3(10, 0, 0))
	var d0 := CreatureAI.flat_dist(m.position, player.global_position)
	_step_all([m], 3.0)
	assert_eq(m.anim, CreatureAI.Anim.HIDDEN, "still buried")
	assert_lt(CreatureAI.flat_dist(m.position, player.global_position), d0 - 2.0, "creeping closer underground")
	var seen := _step_all([m], 12.0)
	assert_true(seen["anims"][m.entity_id].has(CreatureAI.Anim.EMERGE), "the ground rumbles first")
	assert_gt(hits.size(), 0, "then the maw erupts under you")
	assert_eq(hits[0][2], 30.0)


func test_glimmer_swarm_drains_oxygen_and_leaves_at_dawn() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(MIDNIGHT)
	var key := client_key(client)
	var player := await _place_client(host, client, FAR_POS, 0.0, true)
	var warnings: Array = []
	client.world.creatures.drain_warned.connect(func(text: String) -> void: warnings.append(text))
	var drained: Array = []
	host.world.creatures.player_drained.connect(func(_id: int, k: String, amount: float) -> void: drained.append([k, amount]))
	var w := _spawn(host, "glimmer_swarm", player.global_position + Vector3(20, 0, 0))
	_step_all([w], 12.0)
	assert_eq(w.state, CreatureAI.State.SWARM, "drawn to the light")
	assert_lt(CreatureAI.flat_dist(w.position, player.global_position), 3.0, "swirling around you")
	assert_gt(drained.size(), 0, "draining your suit")
	assert_eq(drained[0][0], key)
	assert_true(await eventually(func() -> bool: return warnings.size() > 0), "the drained player is warned")
	assert_lt(warnings.size(), drained.size(), "warnings are throttled")
	host.world.creatures.server_damage(w.entity_id, 1.0, key)
	_step_all([w], 0.5)
	assert_eq(w.state, CreatureAI.State.FLEE, "swatting scatters it")
	host.world.time_service.set_time(NOON)
	var id := w.entity_id
	_step_all([w], 8.0)
	assert_true(await eventually(func() -> bool: return host.world.creatures.get_creature(id) == null), "gone by day")


func test_moss_leviathan_stomps_only_underfoot() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	host.world.time_service.set_time(NOON)
	var player := await _place_client(host, client, FAR_POS)
	var hits := _hits(host)
	var lev := _spawn(host, "moss_leviathan", player.global_position + Vector3(10, 0, 0))
	host.world.creatures.server_damage(lev.entity_id, 30.0, client_key(client))
	_step_all([lev], 3.0)
	assert_eq(hits.size(), 0, "peaceful, even when hit")
	lev.position = Vector3(player.global_position.x, lev.position.y, player.global_position.z)
	_step_all([lev], 2.0)
	assert_gt(hits.size(), 0, "stomped")
	assert_eq(hits[0][2], 20.0)


func test_director_spawns_by_biome_and_time() -> void:
	var pair := await _setup_pair()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var cs := host.world.creatures
	var seen := {}
	for time: float in [NOON, MIDNIGHT]:
		host.world.time_service.set_time(time)
		for biome: String in BIOME_POIS:
			var poi := host.world.environment.get_poi(str(BIOME_POIS[biome]))
			await _place_client(host, client, poi + Vector3(3, 0, 3))
			for i in 8:
				cs.server_director_tick()
			for n in cs.get_creature_nodes():
				var c := n as Creature
				seen[c.def.id] = true
				# Leaders and herd followers alike.
				assert_true(CreatureAI.biome_ok(cs.biome_at(c.position), c.def.spawn),
					"%s spawned in %s" % [c.def.id, cs.biome_at(c.position)])
				assert_true(cs.in_time_window(c.def) or c.def.id == "glimmer_swarm", "%s in its window" % c.def.id)
			for n in cs.get_creature_nodes():
				cs.server_remove((n as Creature).entity_id)
			await wait_physics_frames(2)
	for id: String in ["lantern_grazer", "spire_mantis", "glimmer_swarm", "moss_leviathan"]:
		assert_true(seen.has(id), "%s spawns somewhere" % id)


func test_lantern_grazers_spawn_as_families_that_persist() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	host.world.time_service.set_time(NOON)
	var cs := host.world.creatures
	var def := Content.get_creature("lantern_grazer")
	var base := _meadow_spot(host, float(def.params["group_radius"]))
	var n := cs.server_spawn_group(def, base, 3)
	assert_eq(n, 3)
	var leader_id := 0
	var followers: Array[Creature] = []
	for c in cs.get_creature_nodes():
		var g := c as Creature
		if g.leader_id == 0:
			leader_id = g.entity_id
		else:
			followers.append(g)
	assert_eq(followers.size(), 2, "two follow the leader")
	for f in followers:
		assert_eq(f.leader_id, leader_id)
		assert_lt(CreatureAI.flat_dist(f.position, base), float(def.params["group_radius"]) + 0.1, "close together")
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	host2.world.creatures.ai_enabled = false
	var back := 0
	for c in host2.world.creatures.get_creature_nodes():
		var g := c as Creature
		assert_eq(g.def.id, "lantern_grazer")
		if g.leader_id != 0:
			back += 1
			assert_eq(g.leader_id, leader_id, "family kept")
	assert_eq(back, 2)
	# Saves from before herds (no "leader") still load.
	host2.world.creatures.deserialize({"creatures": [{"id": 9999, "def": "drifter", "pos": Codec.v3(Vector3(40, 0, 40)), "yaw": 0.0, "hp": 40.0}]})
	var old := host2.world.creatures.get_creature(9999)
	assert_not_null(old)
	assert_eq(old.leader_id, 0)


func test_herd_followers_stay_in_their_biome() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	var cs := host.world.creatures
	var def := Content.get_creature("lantern_grazer")
	# A family called in the badlands: the leader is placed by hand, but no follower may leave the meadow.
	var badlands := host.world.environment.get_poi(str(BIOME_POIS["badlands"]))
	assert_eq(cs.biome_at(badlands), "badlands")
	assert_eq(cs.server_spawn_group(def, badlands, 4), 1, "no followers outside the meadow")
	for n in cs.get_creature_nodes():
		cs.server_remove((n as Creature).entity_id)
	var meadow := _meadow_spot(host, float(def.params["group_radius"]))
	assert_eq(cs.server_spawn_group(def, meadow, 4), 4, "a whole family in the meadow")
	for n in cs.get_creature_nodes():
		assert_eq(cs.biome_at((n as Creature).position), "meadow")


## A point whose whole herd circle is meadow, away from shelters and lamps.
func _meadow_spot(host: Session, radius: float) -> Vector3:
	var cs := host.world.creatures
	var center := host.world.environment.get_poi(str(BIOME_POIS["meadow"]))
	for ring in range(1, 12):
		for k in 12:
			var a := TAU * float(k) / 12.0
			var p := center + Vector3(cos(a), 0.0, sin(a)) * float(ring) * 10.0
			var ok := not host.world.is_safe_from_creatures(p)
			for j in 8:
				var b := TAU * float(j) / 8.0
				ok = ok and cs.biome_at(p + Vector3(cos(b), 0.0, sin(b)) * radius) == "meadow"
			if ok and cs.biome_at(p) == "meadow":
				return p
	fail_test("no meadow spot found")
	return center


func test_family_cue_order_and_separate_berths() -> void:
	var host := await start_host({}, "local:host",true)
	var w := host.world
	var cs := w.creatures
	cs.ai_enabled = false
	var site := _meadow_spot(host,4.0)
	w.get_local_player().teleport(site+Vector3(45,3,0))
	var id := cs.server_spawn("lantern_grazer",site+Vector3.BACK*.91,0,site,0)
	var g := cs.get_creature(id)
	assert_false(cs.territory_free(site))
	w.time_service.set_time(MIDNIGHT)
	g.server_step(.21)
	assert_eq(g.anim,CreatureAI.Anim.SLEEP)
	w.time_service.set_time(w.time_service.config.night_end+.02)
	g.server_step(.21)
	assert_eq(g.anim,CreatureAI.Anim.DRINK)
	w.time_service.set_time(w.time_service.config.night_start-.02)
	g.server_step(.21)
	assert_eq(g.anim,CreatureAI.Anim.GREET)
	w.time_service.set_time(NOON)
	g.server_step(.21)
	assert_eq(g.state,CreatureAI.State.MIGRATE)
	w.time_service.server_set_storm(StormCycle.Phase.WARNING,20)
	g.position = site+Vector3.BACK*.91
	g.server_step(.21)
	assert_eq(g.anim,CreatureAI.Anim.SLEEP)
	g.brain.on_hurt(g,"",site)
	g.server_step(.21)
	assert_eq(g.state,CreatureAI.State.FLEE)


func test_family_anchor_and_young_survive_late_join_and_reload() -> void:
	var host := await start_host()
	var cs := host.world.creatures
	cs.ai_enabled = false
	var site := _meadow_spot(host,4.)
	site.y = host.world.get_height(site.x,site.z)+.45
	var adult := cs.server_spawn("lantern_grazer",site,0,site,0)
	var id := cs.server_spawn("lantern_grazer",site+Vector3.RIGHT*8,adult,site,1)
	var child := cs.get_creature(id)
	assert_lt(child.life_scale(),cs.get_creature(adult).life_scale())
	assert_almost_eq(child.position.y,child.ground_y(child.position),.001)
	var client := await join_client(host)
	await eventually(func() -> bool: return client.world.creatures.get_creature(id)!=null)
	var remote := client.world.creatures.get_creature(id)
	assert_eq(remote.nest_slot,1)
	assert_eq(remote.leader_id,adult)
	assert_true(remote.home.is_equal_approx(site))
	assert_eq(host.world.save_service.save_now(),OK)
	client.shutdown(false)
	host.shutdown(false)
	await wait_physics_frames(5)
	var restored := await start_host({"new":false})
	restored.world.creatures.ai_enabled = false
	var saved := restored.world.creatures.get_creature(id)
	assert_true(saved.home.is_equal_approx(site))
	assert_eq(saved.nest_slot,1)
	assert_gt(saved.position.distance_to(saved.home),6.)


func test_grazer_notices_light_movement_and_active_motors() -> void:
	var host := await start_host({}, "local:host",true)
	var w := host.world
	w.creatures.ai_enabled = false
	w.power.auto_tick = false
	var g := _spawn(host,"lantern_grazer",FAR_POS)
	var mind := g.brain as GrazerBrain
	var observer := {"pos":g.position+Vector3.BACK*7,"dead":false,"flashlight":false,"speed":0.,"yaw":0.}
	assert_false(mind._react(g,[observer]))
	observer.flashlight = true
	assert_true(mind._react(g,[observer]))
	assert_eq(g.anim,CreatureAI.Anim.ALERT)
	mind.tick(g,10.)
	observer.flashlight = false
	observer.speed = 2.
	assert_true(mind._react(g,[observer]))
	mind.tick(g,10.)
	var id := w.building.server_place("oxygenator",Transform3D(Basis(),g.position+Vector3.RIGHT*4))
	var m := w.power.get_machine(id)
	m.powered = true
	m.demand_now = 10.
	w.creatures._noise_at = -1000
	assert_true(mind._react(g,[]))
	m.powered = false
	w.creatures._noise_at = -1000
	assert_false(w.creatures.nearest_hum(g.position).is_finite())


func test_family_finishes_morning_trip_and_returns_on_warning() -> void:
	var host := await start_host({}, "local:host",true)
	var w := host.world
	var cs := w.creatures
	cs.ai_enabled = false
	var site := _meadow_spot(host,5.)
	w.get_local_player().teleport(site+Vector3(65,3,0))
	var id := cs.server_spawn("lantern_grazer",site+Vector3.BACK*.91,0,site,0)
	var g := cs.get_creature(id)
	var brain := g.brain as GrazerBrain
	w.time_service.set_time(NOON)
	brain._pasture = site+Vector3.RIGHT*9.
	for i in 100:
		g.server_step(.1)
	assert_gt(CreatureAI.flat_dist(g.position,g.home),4.)
	w.time_service.server_set_storm(StormCycle.Phase.WARNING,28)
	for i in 150:
		g.server_step(.1)
	assert_lt(CreatureAI.flat_dist(g.position,g.home),1.4)
	assert_eq(g.anim,CreatureAI.Anim.SLEEP)


func test_cross_species_alarm_stops_after_one_hop() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	var spot := Vector3(-72,0,60)
	_spawn(host, "stalker", spot)
	var g := _spawn(host, "lantern_grazer", spot + Vector3.RIGHT * 16)
	var d := _spawn(host, "drifter", spot + Vector3.RIGHT * 23)
	var far := _spawn(host, "lantern_grazer", spot + Vector3.RIGHT * 30)
	for animal: Creature in [g,d,far]:
		animal.brain.decide(animal,0.1)
	assert_eq(d.state, CreatureAI.State.FLEE)
	assert_eq(d.alarm_source, Vector3.INF)
	assert_ne(far.state, CreatureAI.State.FLEE)


func test_hunter_distraction_and_commitment() -> void:
	var player := {"key":"one", "pos":Vector3.RIGHT * 17}
	var prey := {"entity":42, "pos":Vector3.RIGHT * 6}
	assert_true(StalkerBrain.distracted(Vector3.ZERO,player,prey,""))
	player.speed = 7.0
	assert_false(StalkerBrain.distracted(Vector3.ZERO,player,prey,""))
	player.speed = 0.0
	assert_false(StalkerBrain.distracted(Vector3.ZERO,player,prey,"one"))
	assert_eq(StalkerBrain.locked_target("c42",[player],[prey]),prey)
	assert_true(StalkerBrain.locked_target("c42",[player],[]).is_empty())
	player.sheltered = true
	assert_true(StalkerBrain.locked_target("one",[player],[prey]).is_empty())


func test_two_lost_pounces_leave_bystander_alone_and_force_a_break() -> void:
	var host := await start_host()
	host.world.creatures.ai_enabled = false
	host.world.time_service.set_time(MIDNIGHT)
	var spot := Vector3(-72,0,60)
	var s := _spawn(host,"stalker",spot)
	var g := _spawn(host,"lantern_grazer",spot + Vector3.RIGHT)
	var hp := g.health
	for i in 2:
		s.enter_state(CreatureAI.State.POUNCE)
		s.target_key = "c999999"
		s.state_time = 0.5
		s.brain.decide(s,0.1)
		assert_eq(s.state, CreatureAI.State.BACKOFF)
		assert_eq(g.health,hp)
	s.brain.decide(s,0.1)
	assert_eq(s.state,CreatureAI.State.PROWL)
	assert_true(s.target_key.is_empty())
	s.brain.tick(s,8.1)
	s.brain.decide(s,0.1)
	assert_eq(s.target_key,"c%d" % g.entity_id)
