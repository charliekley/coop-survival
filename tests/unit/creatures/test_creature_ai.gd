extends GutTest
## Pure AI decision tests (no world needed).

var stalker: CreatureDef
var drifter: CreatureDef


func before_all() -> void:
	stalker = Content.get_creature("stalker")
	drifter = Content.get_creature("drifter")


func _snap(key: String, pos: Vector3, sheltered: bool = false, speed: float = 0.0, dead: bool = false) -> Dictionary:
	return {"key": key, "pos": pos, "sheltered": sheltered, "dead": dead, "speed": speed}


func test_defs_load() -> void:
	assert_not_null(stalker)
	assert_not_null(drifter)
	assert_eq(stalker.behaviour, "night_predator")
	assert_eq(drifter.behaviour, "passive_grazer")
	for def: CreatureDef in [stalker, drifter]:
		for item: String in def.drops:
			assert_true(Content.has_item(item), "drop %s exists" % item)


func test_pick_target_nearest_in_range() -> void:
	var snaps := [_snap("a", Vector3(20, 0, 0)), _snap("b", Vector3(10, 0, 0)), _snap("c", Vector3(40, 0, 0))]
	assert_eq(CreatureAI.pick_target(Vector3.ZERO, snaps, 25.0)["key"], "b")
	assert_true(CreatureAI.pick_target(Vector3.ZERO, [_snap("c", Vector3(40, 0, 0))], 25.0).is_empty())


func test_pick_target_ignores_sheltered_and_dead() -> void:
	var snaps := [_snap("a", Vector3(5, 0, 0), true), _snap("b", Vector3(6, 0, 0), false, 0.0, true), _snap("c", Vector3(20, 0, 0))]
	assert_eq(CreatureAI.pick_target(Vector3.ZERO, snaps, 25.0)["key"], "c")
	assert_true(CreatureAI.pick_target(Vector3.ZERO, [_snap("a", Vector3(5, 0, 0), true)], 25.0).is_empty())


func test_pick_target_prefers_attacker_range() -> void:
	var snaps := [_snap("a", Vector3(30, 0, 0))]
	assert_true(CreatureAI.pick_target(Vector3.ZERO, snaps, 25.0).is_empty())
	assert_eq(CreatureAI.pick_target(Vector3.ZERO, snaps, 25.0, "a")["key"], "a")


func test_drifter_flees_sprinters_and_close_players() -> void:
	var walker := _snap("w", Vector3(8, 0, 0), false, 5.0)
	var sprinter := _snap("s", Vector3(8, 0, 0), false, 8.5)
	var close := _snap("c", Vector3(2, 0, 0), false, 0.0)
	assert_true(CreatureAI.drifter_threat(Vector3.ZERO, [walker], drifter.params).is_empty())
	assert_false(CreatureAI.drifter_threat(Vector3.ZERO, [sprinter], drifter.params).is_empty())
	assert_false(CreatureAI.drifter_threat(Vector3.ZERO, [close], drifter.params).is_empty())
	assert_true(CreatureAI.drifter_threat(Vector3.ZERO, [_snap("far", Vector3(30, 0, 0), false, 9.0)], drifter.params).is_empty())


func test_stalker_state_machine() -> void:
	var S := CreatureAI.State
	var p := stalker.params
	assert_eq(CreatureAI.next_stalker_state(S.PROWL, 0.0, 20.0, true, true, 1.0, true, p), S.STALK)
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 1.0, 10.0, true, true, 1.0, true, p), S.STALK)
	# Behind the target (default angle PI): charges after stalk_time.
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 3.5, 10.0, true, true, 1.0, true, p), S.CHARGE)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 8.0, true, true, 1.0, true, p), S.CHARGE)
	# The charge ends in a pounce from pounce_range; the bite lands when the leap ends.
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 4.5, true, true, 1.0, true, p), S.POUNCE)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 4.5, true, true, 1.0, false, p), S.CHARGE, "bite cooldown")
	assert_eq(CreatureAI.next_stalker_state(S.POUNCE, 0.1, 2.0, true, true, 1.0, true, p), S.POUNCE)
	assert_eq(CreatureAI.next_stalker_state(S.POUNCE, 0.5, 1.0, true, true, 1.0, true, p), S.BITE)
	assert_eq(CreatureAI.next_stalker_state(S.POUNCE, 0.5, INF, false, true, 1.0, true, p), S.BITE, "a leap always lands")
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 7.0, 8.0, true, true, 1.0, true, p), S.STALK)
	assert_eq(CreatureAI.next_stalker_state(S.BACKOFF, 2.0, 5.0, true, true, 1.0, true, p), S.STALK)
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 0.0, INF, false, true, 1.0, true, p), S.PROWL)


func test_guardian_bites_straight_from_the_charge() -> void:
	var S := CreatureAI.State
	var p := Content.get_creature("wreck_crawler").params
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 1.5, true, true, 1.0, true, p), S.BITE, "no pounce_range: bites")
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 1.0, 1.5, true, true, 1.0, false, p), S.CHARGE)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.0, 5.0, true, true, 0.1, true, p), S.RETREAT, "no withdraw: leaves")
	assert_eq(CreatureAI.next_stalker_state(S.STALK, 2.0, 6.0, true, true, 1.0, true, p, {"lit": true}), S.CHARGE,
		"no flinch_time: a flashlight does not scare it")


func test_stalker_retreats_at_dawn_and_withdraws_when_hurt() -> void:
	var S := CreatureAI.State
	var p := stalker.params
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.0, 5.0, true, false, 1.0, true, p), S.RETREAT)
	assert_eq(CreatureAI.next_stalker_state(S.CHARGE, 0.0, 5.0, true, true, 0.2, true, p), S.WITHDRAW)
	assert_eq(CreatureAI.next_stalker_state(S.RETREAT, 0.0, 5.0, true, true, 1.0, true, p), S.RETREAT)
	# Withdrawn: stays away until healed (and at least retreat_time), then hunts again.
	assert_eq(CreatureAI.next_stalker_state(S.WITHDRAW, 20.0, 5.0, true, true, 0.5, true, p), S.WITHDRAW, "not healed")
	assert_eq(CreatureAI.next_stalker_state(S.WITHDRAW, 1.0, 5.0, true, true, 0.9, true, p), S.WITHDRAW, "too soon")
	assert_eq(CreatureAI.next_stalker_state(S.WITHDRAW, 20.0, 5.0, true, true, 0.9, true, p), S.PROWL)
	assert_eq(CreatureAI.next_stalker_state(S.WITHDRAW, 20.0, 5.0, true, false, 0.9, true, p), S.RETREAT, "dawn wins")


func test_spawn_time_and_caps() -> void:
	assert_true(CreatureAI.spawn_time_ok("night", true))
	assert_false(CreatureAI.spawn_time_ok("night", false))
	assert_true(CreatureAI.spawn_time_ok("day", false))
	assert_false(CreatureAI.spawn_time_ok("day", true))
	assert_true(CreatureAI.spawn_time_ok("any", true))
	assert_eq(CreatureAI.max_alive_for(stalker.spawn, stalker.params, 1), 2)
	assert_eq(CreatureAI.max_alive_for(stalker.spawn, stalker.params, 2), 2)
	assert_eq(CreatureAI.max_alive_for(stalker.spawn, stalker.params, 3), 3)
	assert_eq(CreatureAI.max_alive_for(drifter.spawn, drifter.params, 4), 6)


func test_spawn_position_rules() -> void:
	var players: Array = [Vector3(100, 0, 100)]
	var pod := Vector3(6, 0, 4)
	var ok := func(pos: Vector3, sheltered: bool = false) -> bool:
		return CreatureAI.is_valid_spawn_pos(pos, players, pod, 30.0, 50.0, 30.0, sheltered, 300.0)
	assert_true(ok.call(Vector3(140, 0, 100)), "40 m from player")
	assert_false(ok.call(Vector3(110, 0, 100)), "too close to player")
	assert_false(ok.call(Vector3(200, 0, 100)), "too far from player")
	assert_false(ok.call(Vector3(140, 0, 100), true), "sheltered")
	var near_pod: Array = [Vector3(6, 0, 4)]
	assert_false(CreatureAI.is_valid_spawn_pos(Vector3(30, 0, 4), near_pod, pod, 20.0, 50.0, 30.0, false, 300.0), "within pod safe radius")
	assert_false(CreatureAI.is_valid_spawn_pos(Vector3(340, 0, 100), [Vector3(310, 0, 100)], pod, 20.0, 50.0, 30.0, false, 300.0), "outside world")


func test_far_despawn() -> void:
	assert_true(CreatureAI.should_despawn_far(Vector3.ZERO, [Vector3(200, 0, 0)], 150.0))
	assert_false(CreatureAI.should_despawn_far(Vector3.ZERO, [Vector3(200, 0, 0), Vector3(50, 0, 0)], 150.0))
	assert_false(CreatureAI.should_despawn_far(Vector3.ZERO, [], 150.0))
