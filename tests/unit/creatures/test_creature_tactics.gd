extends GutTest
## Pure AI tests for the stalker's tactics, ambushers, swarms, titans, herds and the spawn rules.

const NEW_CREATURES: Array[String] = ["lantern_grazer", "spire_mantis", "glimmer_swarm", "burrow_maw", "moss_leviathan"]
const BEHAVIOURS: Array[String] = ["passive_grazer", "night_predator", "guardian", "ambusher", "swarm", "titan"]

var stalker: CreatureDef
var mantis: CreatureDef
var maw: CreatureDef
var swarm: CreatureDef


func before_all() -> void:
	stalker = Content.get_creature("stalker")
	mantis = Content.get_creature("spire_mantis")
	maw = Content.get_creature("burrow_maw")
	swarm = Content.get_creature("glimmer_swarm")


## A player at `pos` looking along `yaw` (0 = -Z), level.
func _player(key: String, pos: Vector3, yaw: float = 0.0, flashlight: bool = false) -> Dictionary:
	return {"key": key, "pos": pos, "sheltered": false, "dead": false, "speed": 0.0, "yaw": yaw, "pitch": 0.0,
		"flashlight": flashlight}


func _creature(id: int, pos: Vector3, flags: Array) -> Dictionary:
	var s := {"entity": id, "def": "x", "pos": pos, "key": "", "prey": false, "predator": false, "glow": false}
	for f: String in flags:
		s[f] = true
	return s


func test_new_defs_load_with_valid_data() -> void:
	for id in NEW_CREATURES:
		var def := Content.get_creature(id)
		assert_not_null(def, id)
		if def == null:
			continue
		assert_true(BEHAVIOURS.has(def.behaviour), "%s behaviour %s" % [id, def.behaviour])
		for item: String in def.drops:
			assert_true(Content.has_item(item), "%s drop %s exists" % [id, item])
		for b: Variant in def.spawn.get("biomes", []):
			assert_true(BiomeMap.IDS.has(str(b)), "%s biome %s" % [id, b])
		assert_gt(int(def.spawn.get("max_alive", 0)), 0, "%s spawns" % id)
		assert_ne(def.description, "", "%s has a description" % id)


func test_facing_and_flashlight_cone() -> void:
	var p := stalker.params
	# Facing -Z (yaw 0): a stalker 10 m ahead is in front and lit; behind is not.
	var me := _player("a", Vector3.ZERO, 0.0, true)
	var ahead := Vector3(0, 0.8, -10)
	var behind := Vector3(0, 0.8, 10)
	assert_almost_eq(CreatureAI.angle_from_facing(Vector3.ZERO, 0.0, ahead), 0.0, 0.01)
	assert_almost_eq(CreatureAI.angle_from_facing(Vector3.ZERO, 0.0, behind), PI, 0.01)
	assert_almost_eq(CreatureAI.angle_from_facing(Vector3.ZERO, PI * 0.5, Vector3(-10, 0, 0)), 0.0, 0.01, "yaw turns left")
	assert_true(CreatureAI.in_flashlight(ahead, me, p), "in the beam")
	assert_false(CreatureAI.in_flashlight(behind, me, p), "behind")
	assert_false(CreatureAI.in_flashlight(Vector3(10, 0.8, -10), me, p), "45 degrees off: outside the cone")
	assert_false(CreatureAI.in_flashlight(Vector3(0, 0.8, -40), me, p), "beyond the beam's reach")
	assert_false(CreatureAI.in_flashlight(ahead, _player("a", Vector3.ZERO, 0.0, false), p), "light off")
	var looking_up := me.duplicate()
	looking_up["pitch"] = 1.2
	assert_false(CreatureAI.in_flashlight(ahead, looking_up, p), "pointing at the sky")
	assert_eq(CreatureAI.lit_by(ahead, [_player("off", Vector3.ZERO), me], p)["key"], "a")
	assert_true(CreatureAI.lit_by(behind, [me], p).is_empty())


func test_pack_roles_and_goals() -> void:
	assert_eq(CreatureAI.pack_role(5, [5]), CreatureAI.Role.SOLO)
	assert_eq(CreatureAI.pack_role(5, []), CreatureAI.Role.SOLO)
	assert_eq(CreatureAI.pack_role(3, [7, 3]), CreatureAI.Role.FEINT, "lowest id feints")
	assert_eq(CreatureAI.pack_role(7, [7, 3]), CreatureAI.Role.FLANK)
	var p := stalker.params
	assert_lt(absf(CreatureAI.stalk_goal_angle(CreatureAI.Role.FEINT, 1.0, p)), deg_to_rad(45.0), "feinter in front")
	assert_gt(absf(CreatureAI.stalk_goal_angle(CreatureAI.Role.FLANK, 1.0, p)), deg_to_rad(120.0), "flanker behind")
	assert_gt(absf(CreatureAI.stalk_goal_angle(CreatureAI.Role.SOLO, -1.0, p)), deg_to_rad(120.0), "loner behind")


func test_ring_dir_holds_distance_and_slides_to_the_goal() -> void:
	var center := Vector3.ZERO
	# Too far: heads in. Too close: backs out.
	var far := CreatureAI.ring_dir(Vector3(0, 0, 30), center, 0.0, 12.0, 2.0)
	assert_lt(far.z, 0.0, "closes in")
	var close := CreatureAI.ring_dir(Vector3(0, 0, 5), center, 0.0, 12.0, 2.0)
	assert_gt(close.z, 0.0, "backs off")
	# On the ring at the goal bearing (bearing 0 = +Z): stays put.
	assert_eq(CreatureAI.ring_dir(Vector3(0, 0, 12), center, 0.0, 12.0, 2.0), Vector3.ZERO)
	# On the ring a quarter turn off: slides round toward the goal, keeping its distance.
	var pos := Vector3(12, 0, 0)
	var goal := 0.0
	var d := CreatureAI.ring_dir(pos, center, goal, 12.0, 2.0)
	var before := absf(wrapf(goal - CreatureAI.bearing_of(pos), -PI, PI))
	var after := absf(wrapf(goal - CreatureAI.bearing_of(pos + d), -PI, PI))
	assert_lt(after, before, "moves toward the goal bearing")
	assert_almost_eq(d.dot(CreatureAI.dir_xz(center, pos)), 0.0, 0.05, "sideways, not in or out")


func test_charge_waits_for_the_back_or_patience() -> void:
	var p := stalker.params
	var front := 0.2
	var back := PI * 0.9
	assert_false(CreatureAI.wants_charge(1.0, back, CreatureAI.Role.SOLO, p), "stalks first")
	assert_true(CreatureAI.wants_charge(3.5, back, CreatureAI.Role.SOLO, p), "from behind")
	assert_false(CreatureAI.wants_charge(3.5, front, CreatureAI.Role.SOLO, p), "not while you face it")
	assert_true(CreatureAI.wants_charge(9.0, front, CreatureAI.Role.SOLO, p), "patience runs out")
	assert_true(CreatureAI.wants_charge(3.5, front, CreatureAI.Role.FEINT, p), "the feinter shows itself")
	var S0 := CreatureAI.State
	assert_eq(CreatureAI.next_stalker_state(S0.STALK, 0.2, 15.0, true, true, 1.0, true, p, {"prey": true}), S0.STALK)
	assert_eq(CreatureAI.next_stalker_state(S0.STALK, 0.6, 15.0, true, true, 1.0, true, p, {"prey": true}), S0.CHARGE,
		"prey gets run down after a moment")
	var S := CreatureAI.State
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 3.5, 12.0, true, true, 1.0, true, p, {"angle": front}), S.STALK)
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 3.5, 12.0, true, true, 1.0, true, p, {"angle": back}), S.CHARGE)


func test_feint_breaks_off() -> void:
	var p := stalker.params
	var S := CreatureAI.State
	var feint := {"role": CreatureAI.Role.FEINT, "angle": 0.0}
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.5, 10.0, true, true, 1.0, true, p, feint), S.CHARGE)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.5, 5.5, true, true, 1.0, true, p, feint), S.BACKOFF, "fake charge")
	var flank := {"role": CreatureAI.Role.FLANK, "angle": PI}
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.5, 4.5, true, true, 1.0, true, p, flank), S.POUNCE, "the real one")


func test_flashlight_flinch() -> void:
	var p := stalker.params
	var S := CreatureAI.State
	var lit := {"lit": true, "flinch_ready": true}
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 1.0, 12.0, true, true, 1.0, true, p, lit), S.FLINCH)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 12.0, true, true, 1.0, true, p, lit), S.FLINCH, "a charge from afar breaks")
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 4.0, true, true, 1.0, true, p, lit), S.POUNCE, "too late: committed")
	assert_eq(CreatureAI.next_stalker_state(S.POUNCE, 0.1, 2.0, true, true, 1.0, true, p, lit), S.POUNCE, "mid-air")
	var cooling := {"lit": true, "flinch_ready": false}
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 1.0, 12.0, true, true, 1.0, true, p, cooling), S.STALK, "cooldown")
	assert_eq(CreatureAI.next_stalker_state(S.FLINCH, 0.2, 12.0, true, true, 1.0, true, p, lit), S.FLINCH)
	assert_eq(CreatureAI.next_stalker_state(S.FLINCH, 1.0, 12.0, true, true, 1.0, true, p, lit), S.BACKOFF, "backs out of the beam")


func test_hunt_targets_players_then_prey() -> void:
	var me := _player("a", Vector3(10, 0, 0))
	var grazer := _creature(9, Vector3(5, 0, 0), ["prey"])
	var other_stalker := _creature(4, Vector3(3, 0, 0), ["predator"])
	var cs := [grazer, other_stalker]
	assert_eq(CreatureAI.pick_hunt_target(Vector3.ZERO, [me], cs, 25.0, "", true)["key"], "a", "players first")
	assert_eq(int(CreatureAI.pick_hunt_target(Vector3.ZERO, [], cs, 25.0, "", true)["entity"]), 9, "then prey")
	assert_true(CreatureAI.pick_hunt_target(Vector3.ZERO, [], cs, 25.0, "", false).is_empty(), "guardians don't hunt")
	assert_true(CreatureAI.pick_hunt_target(Vector3.ZERO, [], [grazer], 25.0, "", true, 9).is_empty(), "not itself")
	assert_eq(CreatureService.snapshot_key(grazer), "c9")
	assert_eq(CreatureService.snapshot_key(me), "a")
	assert_eq(CreatureService.snapshot_key({}), "")


func test_grazers_flee_predators() -> void:
	var p := Content.get_creature("lantern_grazer").params
	var near := _creature(2, Vector3(8, 0, 0), ["predator"])
	var far := _creature(3, Vector3(40, 0, 0), ["predator"])
	var friend := _creature(4, Vector3(2, 0, 0), ["prey"])
	assert_eq(int(CreatureAI.predator_threat(Vector3.ZERO, [far, near, friend], p)["entity"]), 2)
	assert_true(CreatureAI.predator_threat(Vector3.ZERO, [far, friend], p).is_empty())
	assert_true(CreatureAI.predator_threat(Vector3.ZERO, [near], {}).is_empty(), "no predator_flee_range: unafraid")


func test_ambusher_states() -> void:
	var S := CreatureAI.State
	var p := mantis.params
	assert_eq(CreatureAI.next_ambusher_state(S.HIDDEN, 5.0, 8.0, true, false, true, 0.0, p), S.HIDDEN, "out of range")
	assert_eq(CreatureAI.next_ambusher_state(S.HIDDEN, 5.0, 4.0, true, false, true, 0.0, p), S.UNFOLD, "close: unfolds")
	assert_eq(CreatureAI.next_ambusher_state(S.HIDDEN, 5.0, INF, false, true, true, 0.0, p), S.UNFOLD, "hit: wakes")
	assert_eq(CreatureAI.next_ambusher_state(S.UNFOLD, 0.3, 4.0, true, false, true, 0.0, p), S.UNFOLD, "the tell")
	assert_eq(CreatureAI.next_ambusher_state(S.UNFOLD, 0.8, 4.0, true, false, true, 0.0, p), S.BITE, "strike")
	assert_eq(CreatureAI.next_ambusher_state(S.BITE, 0.0, 4.0, true, false, true, 0.0, p), S.CHARGE)
	assert_eq(CreatureAI.next_ambusher_state(S.CHARGE, 1.0, 6.0, true, false, true, 3.0, p), S.CHARGE, "chases")
	assert_eq(CreatureAI.next_ambusher_state(S.CHARGE, 1.0, 2.0, true, false, true, 3.0, p), S.BITE, "slashes again")
	assert_eq(CreatureAI.next_ambusher_state(S.CHARGE, 5.0, 6.0, true, false, true, 3.0, p), S.RETURN, "gives up")
	assert_eq(CreatureAI.next_ambusher_state(S.CHARGE, 1.0, 6.0, true, false, true, 25.0, p), S.RETURN, "leash")
	assert_eq(CreatureAI.next_ambusher_state(S.RETURN, 1.0, 6.0, true, false, true, 5.0, p), S.RETURN, "walking home")
	assert_eq(CreatureAI.next_ambusher_state(S.RETURN, 4.0, 6.0, true, false, true, 0.5, p), S.HIDDEN, "a rock again")
	# The burrow maw doesn't chase: it goes straight back under.
	assert_eq(CreatureAI.next_ambusher_state(S.CHARGE, 0.1, 2.0, true, false, false, 0.0, maw.params), S.RETURN)


func test_ambushers_are_territorial() -> void:
	var grazer := _creature(9, Vector3(3, 0, 0), ["prey"])
	var stalker_snap := _creature(4, Vector3(2, 0, 0), ["predator"])
	var leviathan := _creature(5, Vector3(1, 0, 0), ["glow"])
	assert_eq(int(CreatureAI.pick_ambush_target(Vector3.ZERO, [], [grazer, stalker_snap, leviathan], 5.0)["entity"]), 4,
		"the nearest intruder")
	assert_eq(int(CreatureAI.pick_ambush_target(Vector3.ZERO, [], [grazer, leviathan], 5.0)["entity"]), 9)
	assert_true(CreatureAI.pick_ambush_target(Vector3.ZERO, [], [leviathan], 5.0).is_empty(), "titans are left alone")
	assert_eq(CreatureAI.pick_ambush_target(Vector3.ZERO, [_player("a", Vector3(4, 0, 0))], [grazer], 5.0)["key"], "a")


func test_swarm_is_drawn_to_light() -> void:
	var lit := _player("lit", Vector3(25, 0, 0), 0.0, true)
	var dark := _player("dark", Vector3(5, 0, 0))
	var bulb := _creature(7, Vector3(15, 0, 0), ["glow"])
	var attract := float(swarm.params["attract_range"])
	assert_eq(CreatureAI.swarm_lure(Vector3.ZERO, [dark, lit], [bulb], attract, swarm.aggro_range)["key"], "lit", "flashlight first")
	assert_eq(int(CreatureAI.swarm_lure(Vector3.ZERO, [dark], [bulb], attract, swarm.aggro_range)["entity"]), 7, "then glow")
	assert_eq(CreatureAI.swarm_lure(Vector3.ZERO, [dark], [], attract, swarm.aggro_range)["key"], "dark", "then anyone close")
	assert_true(CreatureAI.swarm_lure(Vector3.ZERO, [_player("far", Vector3(20, 0, 0))], [], attract, swarm.aggro_range).is_empty())
	assert_almost_eq(CreatureAI.swarm_drain(1.0, 2.0, swarm.params), float(swarm.params["drain_per_s"]) * 2.0, 0.001)
	assert_eq(CreatureAI.swarm_drain(10.0, 2.0, swarm.params), 0.0, "out of reach")
	# Orbit: far away it heads in, on the ring it circles.
	assert_gt(CreatureAI.swarm_dir(Vector3(20, 0, 0), Vector3.ZERO, 1.5, 1.0).dot(Vector3.LEFT), 0.9)
	assert_almost_eq(CreatureAI.swarm_dir(Vector3(1.5, 0, 0), Vector3.ZERO, 1.5, 1.0).dot(Vector3.LEFT), 0.0, 0.05)


func test_titan_underfoot() -> void:
	var under := _player("u", Vector3(1, 0, 1))
	var beside := _player("b", Vector3(8, 0, 0))
	var sheltered := _player("s", Vector3(0, 0, 0))
	sheltered["sheltered"] = true
	var out := CreatureAI.underfoot(Vector3.ZERO, [under, beside, sheltered], 3.5)
	assert_eq(out.size(), 1)
	assert_eq(out[0]["key"], "u")


func test_time_windows_biomes_and_groups() -> void:
	assert_true(CreatureAI.in_time_window(0.5, 0.25, 0.75))
	assert_false(CreatureAI.in_time_window(0.9, 0.25, 0.75))
	assert_true(CreatureAI.in_time_window(0.9, 0.72, 0.2), "wraps past midnight")
	assert_true(CreatureAI.in_time_window(0.1, 0.72, 0.2))
	assert_false(CreatureAI.in_time_window(0.5, 0.72, 0.2))
	assert_true(CreatureAI.spawn_window_ok(swarm.spawn, false, 0.74), "swarms rise at dusk")
	assert_true(CreatureAI.spawn_window_ok(swarm.spawn, true, 0.05))
	assert_false(CreatureAI.spawn_window_ok(swarm.spawn, false, 0.5), "not at noon")
	assert_false(CreatureAI.spawn_window_ok(stalker.spawn, false, 0.5))
	assert_true(CreatureAI.spawn_window_ok({}, false, 0.5), "old defs: any time")
	assert_true(CreatureAI.biome_ok("badlands", mantis.spawn))
	assert_false(CreatureAI.biome_ok("meadow", mantis.spawn))
	assert_true(CreatureAI.biome_ok("meadow", stalker.spawn), "no biome list: anywhere")
	var grazer := Content.get_creature("lantern_grazer").params
	assert_eq(CreatureAI.group_size(grazer, 0.0), 3)
	assert_eq(CreatureAI.group_size(grazer, 0.99), 4)
	assert_eq(CreatureAI.group_size(stalker.params, 0.7), 1, "loners")
	assert_eq(CreatureAI.herd_center(Vector3.ZERO, true, Vector3(5, 0, 5)), Vector3(5, 0, 5))
	assert_eq(CreatureAI.herd_center(Vector3.ZERO, false, Vector3(5, 0, 5)), Vector3.ZERO)
