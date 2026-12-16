extends GutTest
## Client-side presentation: stalker poses, placeholder shapes for every kind, synthesized sounds.

const ALL_ANIMS: Array[int] = [
	CreatureAI.Anim.IDLE, CreatureAI.Anim.WALK, CreatureAI.Anim.RUN, CreatureAI.Anim.ATTACK, CreatureAI.Anim.STALK,
	CreatureAI.Anim.POUNCE, CreatureAI.Anim.FLINCH, CreatureAI.Anim.HIDDEN, CreatureAI.Anim.EMERGE, CreatureAI.Anim.DEAD,
]
const DT: float = 1.0 / 30.0


func _build(def_id: String) -> CreatureVisuals:
	var def := Content.get_creature(def_id)
	var vis := CreatureVisuals.new()
	add_child_autofree(vis.build(def.behaviour, 0.3, def.id))
	return vis


## Runs `frames` frames of one anim; returns the end time.
func _run(vis: CreatureVisuals, anim: int, frames: int, t0: float = 0.0, death: float = 0.0) -> float:
	var t := t0
	for i in frames:
		t += DT
		vis.animate(t, anim, 1.0, 0.0, death, DT)
	return t


func test_every_kind_builds_and_animates_every_anim() -> void:
	for id: String in Content.creatures.keys():
		var vis := _build(id)
		assert_not_null(vis.root, id)
		assert_gt(vis.root.find_children("*", "GeometryInstance3D", true, false).size(), 0, "%s has geometry" % id)
		var t := 0.0
		for a in ALL_ANIMS:
			t = _run(vis, a, 5, t, 0.5 if a == CreatureAI.Anim.DEAD else 0.0)
		vis.animate(t, CreatureAI.Anim.IDLE, 0.0, 1.0, 0.0, DT)
	assert_true(_build("glimmer_swarm").get_shape() is SwarmShape)
	assert_true(_build("spire_mantis").get_shape() is MantisShape)
	assert_true(_build("burrow_maw").get_shape() is MawShape)
	assert_true(_build("moss_leviathan").get_shape() is LeviathanShape)
	assert_true(_build("lantern_grazer").get_shape() is GrazerShape)
	assert_true(_build("drifter").get_shape() is DrifterShape)
	assert_true(_build("wreck_crawler").get_shape() is CrawlerShape)
	assert_null(_build("stalker").get_shape(), "the stalker drives its rigged model directly")


func test_stalker_crouches_pounces_flinches_and_collapses() -> void:
	var vis := _build("stalker")
	assert_true(vis.has_model())
	var t := _run(vis, CreatureAI.Anim.IDLE, 30)
	var rest_y := vis.root.position.y
	var idle_neck := vis.get_bone_offset("Neck")
	t = _run(vis, CreatureAI.Anim.STALK, 30, t)
	assert_gt(float(vis.get_pose_weights()["crouch"]), 0.9, "crouched")
	assert_lt(vis.root.position.y, rest_y - 0.2, "body low to the ground")
	assert_gt(vis.get_bone_offset("Neck"), 0.15, "head held low")
	t = _run(vis, CreatureAI.Anim.POUNCE, 5, t)
	assert_gt(float(vis.get_pose_weights()["pounce"]), 0.5, "pounce pose")
	assert_gt(vis.root.position.y, rest_y, "airborne")
	assert_gt(vis.get_bone_offset("Spine0"), 0.03, "front rears up")
	t = _run(vis, CreatureAI.Anim.FLINCH, 15, t)
	assert_gt(float(vis.get_pose_weights()["flinch"]), 0.9, "flinch pose")
	assert_gt(vis.get_bone_offset("Neck"), 0.3, "head jerks back")
	t = _run(vis, CreatureAI.Anim.IDLE, 60, t)
	assert_lt(float(vis.get_pose_weights()["flinch"]), 0.05, "recovers")
	assert_ne(vis.get_bone_offset("Neck"), idle_neck, "idle head keeps moving")
	_run(vis, CreatureAI.Anim.DEAD, 5, t, 1.0)
	assert_lt(vis.root.position.y, rest_y - 0.5, "slumps to the ground")
	assert_gt(vis.root.rotation.z, 0.3, "rolls onto its side")
	assert_gt(vis.get_bone_offset("Leg0_Upper"), 0.5, "legs buckle")
	assert_almost_eq(vis.root.scale.x, 1.0, 0.001, "the model collapses instead of shrinking")


func test_hit_makes_the_stalker_flinch() -> void:
	var vis := _build("stalker")
	for i in 10:
		vis.animate(DT * i, CreatureAI.Anim.WALK, 1.0, 1.0, 0.0, DT)
	assert_gt(float(vis.get_pose_weights()["flinch"]), 0.4)


func test_mantis_unfolds_from_a_rock() -> void:
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	var t := _run(vis, CreatureAI.Anim.HIDDEN, 30)
	assert_lt(shape.get_unfold(), 0.05, "folded up")
	var hidden_arm := shape.get_arm_angle()
	_run(vis, CreatureAI.Anim.EMERGE, 30, t)
	assert_gt(shape.get_unfold(), 0.9, "unfolded")
	assert_gt(shape.get_arm_angle(), hidden_arm + 1.0, "scythes raised")


func test_maw_erupts_from_the_ground() -> void:
	var vis := _build("burrow_maw")
	var shape := vis.get_shape() as MawShape
	var t := _run(vis, CreatureAI.Anim.HIDDEN, 30)
	assert_lt(shape.get_rise(), 0.0, "buried")
	_run(vis, CreatureAI.Anim.ATTACK, 20, t)
	assert_gt(shape.get_rise(), 1.5, "mouth up")


func test_synthesized_sounds() -> void:
	for id: String in CreatureSounds.SOUNDS.keys():
		var s := CreatureSounds.stream(id)
		assert_not_null(s, id)
		assert_gt(s.data.size(), 1000, "%s has samples" % id)
		var peak := 0
		for i in range(0, s.data.size() - 1, 64):
			peak = maxi(peak, absi(s.data.decode_s16(i)))
		assert_gt(peak, 10000, "%s is audible" % id)
	assert_eq(CreatureSounds.stream("stalker_call"), CreatureSounds.stream("stalker_call"), "cached")
	var voices := {"stalker": "stalker", "drifter": "drifter", "lantern_grazer": "trill", "spire_mantis": "mantis",
		"burrow_maw": "maw", "glimmer_swarm": "swarm", "moss_leviathan": "titan", "wreck_crawler": "crawler"}
	for id: String in voices:
		assert_eq(CreatureSounds.voice_for(Content.get_creature(id)), voices[id], id)
		assert_true(CreatureSounds.CALL_TIMES.has(voices[id]), "voice %s known" % voices[id])


func test_distant_cosmetics_and_decision_budget() -> void:
	assert_eq(Creature.pose_interval(20.0*20.0),0.0)
	assert_eq(Creature.pose_interval(50.0*50.0),1.0/24.0)
	assert_eq(Creature.pose_interval(100.0*100.0),0.1)
	var c := Creature.new()
	assert_eq(c.decision_period(0.1),0.1)
	c._distant = true
	assert_eq(c.decision_period(0.1),0.35)
	assert_eq(c.decision_period(0.5),0.5)
	c.target_key = "local:host"
	assert_eq(c.decision_period(0.1),0.1)
	c.free()
