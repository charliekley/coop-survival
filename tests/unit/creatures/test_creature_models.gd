extends GutTest
## Creature models (tools/blender/creatures_models.py → assets/models/creatures/<id>.glb): loading, the
## named parts each shape animates, triangle budgets, materials, and the procedural fallback.

const DT: float = 1.0 / 30.0
const ALL_ANIMS: Array[int] = [
	CreatureAI.Anim.IDLE, CreatureAI.Anim.WALK, CreatureAI.Anim.RUN, CreatureAI.Anim.ATTACK, CreatureAI.Anim.STALK,
	CreatureAI.Anim.POUNCE, CreatureAI.Anim.FLINCH, CreatureAI.Anim.HIDDEN, CreatureAI.Anim.EMERGE, CreatureAI.Anim.DEAD,
]
## Integrated graphics: triangle budgets per model.
const BUDGET: int = 6000
const LEVIATHAN_BUDGET: int = 15000
## Kinds with a model, the shape that drives it, and the parts the shape looks up.
const MODELS := {
	"drifter": ["DrifterShape", ["Bell_Clear", "Core", "Fin0", "Fin1", "Tail", "Tendril0", "Tendril5", "Tendril0_Tip"]],
	"wreck_crawler": ["CrawlerShape", ["Body", "Claw0", "Claw1", "Claw0_Pincer", "Leg0", "Leg3", "Leg3_Lower"]],
	"lantern_grazer": ["GrazerShape", ["Body", "Head", "Stalk", "Tail", "Leg0", "Leg5"]],
	"spire_mantis": ["MantisShape", ["Body", "Head", "Abdomen", "Arm0", "Arm1", "Arm1_Blade", "Leg0", "Leg3", "Leg3_Lower", "Leg3_Foot"]],
	"burrow_maw": ["MawShape", ["Mound", "Seg0", "Seg3", "Mouth", "Feeler0", "Feeler8"]],
	"moss_leviathan": ["LeviathanShape", ["Body", "Head", "Tendril0", "Tendril5", "Leg0", "Leg3", "Leg0_Lower", "Leg3_Lower"]],
}
const MISSING_MODEL := "res://assets/models/creatures/does_not_exist.glb"


## Stand-in for GameEnvironment's flora materials.
class FakeEnvironment extends Node:
	var spire := ShaderMaterial.new()

	func get_flora_material(id: String) -> Material:
		return spire if id == MantisShape.SPIRE_FLORA_ID else null


func _build(def_id: String, model_path: String = "") -> CreatureVisuals:
	var def := Content.get_creature(def_id)
	var vis := CreatureVisuals.new()
	add_child_autofree(vis.build(def.behaviour, 0.3, def.id, model_path))
	return vis


func _run(vis: CreatureVisuals, anim: int, frames: int, t0: float = 0.0, flash: float = 0.0) -> float:
	var t := t0
	for i in frames:
		t += DT
		vis.animate(t, anim, 1.0, flash, 0.0, DT)
	return t


func _part(vis: CreatureVisuals, part_name: String) -> Node3D:
	return vis.get_shape().model.part(part_name)


func test_every_kind_loads_its_model_with_named_parts_in_budget() -> void:
	for id: String in MODELS:
		var vis := _build(id)
		var shape := vis.get_shape()
		assert_not_null(shape, id)
		assert_true(vis.has_model(), "%s uses its model" % id)
		assert_eq(shape.get_script().get_global_name(), StringName(MODELS[id][0]), "%s shape" % id)
		for part_name: String in MODELS[id][1]:
			assert_not_null(shape.model.part(part_name), "%s has part %s" % [id, part_name])
		var tris := shape.model.triangle_count()
		assert_gt(tris, 500, "%s has real geometry" % id)
		assert_lt(tris, LEVIATHAN_BUDGET if id == "moss_leviathan" else BUDGET, "%s within its triangle budget" % id)
		for mi: MeshInstance3D in shape.model.root.find_children("*", "MeshInstance3D", true, false):
			var textured := mi.material_override is StandardMaterial3D \
				and (mi.material_override as StandardMaterial3D).albedo_texture != null
			assert_true(mi.material_override is ShaderMaterial or textured,
				"%s %s drawn with the creature shader or its own texture" % [id, mi.name])


func test_models_are_per_creature_and_path_is_overridable() -> void:
	var a := _build("wreck_crawler")
	var b := _build("wreck_crawler")
	assert_ne(a.get_shape().model.get_materials()[0], b.get_shape().model.get_materials()[0],
		"each creature has its own material (local hit flash)")
	assert_eq(CreatureModel.path_for("drifter"), "res://assets/models/creatures/drifter.glb")
	assert_eq(CreatureModel.path_for("drifter", {"model": "res://x.glb"}), "res://x.glb")
	assert_null(CreatureModel.load_model(MISSING_MODEL))
	assert_null(CreatureModel.load_model(""))


func test_missing_model_falls_back_to_the_procedural_shape() -> void:
	for id: String in Content.creatures.keys():
		if id == "stalker":
			continue
		var vis := _build(id, MISSING_MODEL)
		assert_false(vis.has_model(), "%s: no model" % id)
		assert_not_null(vis.get_shape(), "%s keeps its shape" % id)
		assert_gt(vis.root.find_children("*", "GeometryInstance3D", true, false).size(), 0, "%s placeholder geometry" % id)
		var t := 0.0
		for a in ALL_ANIMS:
			t = _run(vis, a, 4, t)
		vis.animate(t, CreatureAI.Anim.DEAD, 0.0, 1.0, 0.7, DT)


func test_a_model_missing_parts_still_animates() -> void:
	# A replacement model (say an image-to-3D mesh) without this shape's parts: stand-ins keep it working.
	var wrong := "res://assets/models/creatures/burrow_maw.glb"
	for id: String in MODELS:
		if id == "burrow_maw":
			wrong = "res://assets/models/creatures/drifter.glb"
		var vis := _build(id, wrong)
		assert_true(vis.has_model(), id)
		var t := 0.0
		for a in ALL_ANIMS:
			t = _run(vis, a, 3, t)
		assert_true(true, "%s animated without its parts" % id)


func test_drifter_trails_its_tendrils_and_paddles() -> void:
	var vis := _build("drifter")
	var tendril := _part(vis, "Tendril0")
	var fin := _part(vis, "Fin0")
	var t := _run(vis, CreatureAI.Anim.IDLE, 60)
	var idle_x := tendril.rotation.x
	_run(vis, CreatureAI.Anim.RUN, 60, t)
	assert_lt(tendril.rotation.x, idle_x - 0.3 * DrifterShape.MODEL_TENDRIL_MOTION, "tendrils swing back when it flees")
	assert_ne(fin.rotation.z, 0.0, "flippers paddle")


func test_crawler_scuttles_raises_its_claws_and_snaps() -> void:
	var vis := _build("wreck_crawler")
	var claw := _part(vis, "Claw0")
	var leg := _part(vis, "Leg0")
	var t := _run(vis, CreatureAI.Anim.IDLE, 30)
	var idle_claw := claw.rotation.x
	var swings := {}
	for i in 12:
		t = _run(vis, CreatureAI.Anim.WALK, 2, t)
		swings[snappedf(leg.rotation.y, 0.05)] = true
	assert_gt(swings.size(), 3, "legs step")
	t = _run(vis, CreatureAI.Anim.STALK, 30, t)
	assert_gt(claw.rotation.x, idle_claw + 0.3, "claws raised while stalking")
	assert_lt(vis.root.position.y, -0.05, "creeps low")
	_run(vis, CreatureAI.Anim.ATTACK, 8, t)
	assert_lt(claw.rotation.x, 0.0, "claws strike down")


func test_crawler_model_is_textured_legged_and_its_vents_glow_at_night() -> void:
	var vis := _build("wreck_crawler")
	var shape := vis.get_shape()
	var legs := shape.model.parts("Leg")
	assert_gte(legs.size(), 4, "legs cut from the generated mesh")
	var sides := {}
	for leg in legs:
		sides[signf(leg.position.x)] = true
		assert_not_null(shape.model.part("%s_Lower" % leg.name), "%s has a shin" % leg.name)
		assert_lt(leg.position.y, 0.0, "%s hip below the body centre" % leg.name)
	assert_eq(sides.size(), 2, "legs on both sides")
	var mat := shape.model.get_materials()[0] as StandardMaterial3D
	assert_not_null(mat, "textured material")
	assert_not_null(mat.emission_texture, "baked vent glow map")
	vis.animate(1.0, CreatureAI.Anim.IDLE, 0.0, 0.0, 0.0, DT)
	var day := mat.emission_energy_multiplier
	vis.animate(1.0, CreatureAI.Anim.IDLE, 1.0, 0.0, 0.0, DT)
	assert_gt(mat.emission_energy_multiplier, day * 1.5, "vents glow brighter at night")
	# Gait: the front pair steps in antiphase.
	var t := 0.0
	var opposite := false
	for i in 30:
		t = _run(vis, CreatureAI.Anim.WALK, 1, t)
		if absf(legs[0].rotation.y) > 0.1 and signf(legs[0].rotation.y) == signf(legs[1].rotation.y):
			opposite = true
	assert_true(opposite, "left and right front legs swing opposite ways (mirrored, so same sign)")


func test_grazer_model_grazes_and_walks() -> void:
	var vis := _build("lantern_grazer")
	var head := _part(vis, "Head")
	var leg := _part(vis, "Leg0")
	var dips := 0.0
	var t := 0.0
	for i in 120:
		t = _run(vis, CreatureAI.Anim.IDLE, 1, t)
		dips = minf(dips, head.rotation.x)
	assert_lt(dips, -0.2, "head dips to graze")
	_run(vis, CreatureAI.Anim.WALK, 7, t)
	assert_ne(leg.rotation.x, 0.0, "legs walk")


func test_leviathan_model_walks_bends_its_knees_and_glows() -> void:
	var vis := _build("moss_leviathan")
	var leg := _part(vis, "Leg0")
	var head := _part(vis, "Head")
	assert_eq(head.get_parent(), _part(vis, "Body"), "the head rides on the body")
	assert_eq(_part(vis, "Tendril0").get_parent(), head, "the tendrils follow the head")
	var knee := _part(vis, "Leg0_Lower")
	assert_eq(knee.get_parent(), leg, "the lower leg hangs from the upper")
	var bends := 0.0
	var t := 0.0
	for i in 90:
		t = _run(vis, CreatureAI.Anim.WALK, 1, t)
		bends = minf(bends, knee.rotation.x)
	assert_gt(absf(leg.rotation.x) + absf(_part(vis, "Leg1").rotation.x), 0.05, "legs swing")
	assert_lt(bends, -0.5 * LeviathanShape.KNEE_BEND, "the knee bends during a step")
	var mat := vis.get_shape().model.get_materials()[0] as StandardMaterial3D
	assert_not_null(mat.emission_texture, "the mushrooms' glow map")
	assert_gt(mat.emission_energy_multiplier, 1.0, "mushrooms glow at night")


func test_leviathan_model_stands_on_its_feet() -> void:
	var vis := _build("moss_leviathan")
	var hover := float(Content.get_creature("moss_leviathan").params["hover"])
	assert_eq(_part(vis, "Body").position, Vector3.ZERO, "the body pivot is the creature origin")
	var lowest := INF
	for i in 4:
		var mi := _part(vis, "Leg%d_Lower" % i) as MeshInstance3D
		var box := mi.global_transform * mi.get_aabb()
		lowest = minf(lowest, box.position.y)
	assert_almost_eq(lowest - vis.root.global_position.y, -hover, 0.2, "feet on the ground")
	var head := _part(vis, "Head")
	assert_lt((head.global_position - vis.root.global_position).z, 0.0, "the head is at the front (-Z)")


func test_leviathan_placeholder_bends_its_knees() -> void:
	var vis := _build("moss_leviathan", MISSING_MODEL)
	var shape := vis.get_shape() as LeviathanShape
	var bends := 0.0
	var t := 0.0
	for i in 90:
		t = _run(vis, CreatureAI.Anim.WALK, 1, t)
		bends = minf(bends, shape.get_knees()[0].rotation.x)
	assert_lt(bends, -0.5 * LeviathanShape.KNEE_BEND, "the placeholder's knees bend too")


func test_maw_model_curls_up_buried_and_lunges_out() -> void:
	var vis := _build("burrow_maw")
	var shape := vis.get_shape() as MawShape
	var skel := vis.root.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	assert_not_null(skel, "skinned body")
	var head := skel.find_bone("Seg3")
	var feeler := skel.find_bone("Feeler0")
	var t := _run(vis, CreatureAI.Anim.HIDDEN, 60)
	assert_lt(shape.get_rise(), 0.0, "mouth under the sand")
	var buried := skel.get_bone_pose_rotation(head)
	var buried_root := skel.get_bone_pose_position(skel.find_bone("Seg0"))
	var feeler_a := skel.get_bone_pose_rotation(feeler)
	t = _run(vis, CreatureAI.Anim.ATTACK, 30, t)
	assert_gt(shape.get_rise(), 1.5, "mouth up at the victim's head")
	assert_gt(buried.angle_to(skel.get_bone_pose_rotation(head)), 0.5, "the head uncurls from mouth-up")
	assert_gt(skel.get_bone_pose_position(skel.find_bone("Seg0")).distance_to(buried_root), 2.0, "the body rose")
	assert_gt(feeler_a.angle_to(skel.get_bone_pose_rotation(feeler)), 0.05, "feelers move")
	var glows := shape.model.get_materials().filter(
		func(m: Material) -> bool: return m is StandardMaterial3D and (m as StandardMaterial3D).emission_texture != null)
	assert_eq(glows.size(), 1, "throat and feeler tips glow from the skin's emission texture")


func test_hit_flash_reaches_the_model_material() -> void:
	# The grazer is a textured (TRELLIS) model: the flash rides on its material's emission colour.
	var vis := _build("lantern_grazer")
	var mat := vis.get_shape().model.get_materials()[0] as StandardMaterial3D
	assert_not_null(mat, "the grazer keeps its own textured material")
	_run(vis, CreatureAI.Anim.IDLE, 2, 0.0, 1.0)
	assert_gt(mat.emission.r * mat.emission_energy_multiplier, 0.5, "flash on hit")
	_run(vis, CreatureAI.Anim.IDLE, 2, 1.0, 0.0)
	assert_almost_eq(mat.emission.r, 0.0, 0.001, "and off again")


func test_grazer_model_is_cut_into_six_legs_and_its_bulb_glows_at_night() -> void:
	var vis := _build("lantern_grazer")
	var shape := vis.get_shape()
	var legs := shape.model.parts("Leg")
	assert_eq(legs.size(), 6, "six legs found in the mesh")
	var left := legs.filter(func(l: Node3D) -> bool: return l.position.x < 0.0)
	assert_eq(left.size(), 3, "three a side")
	var hover := float(Content.get_creature("lantern_grazer").params["hover"])
	for leg in legs:
		assert_between(leg.position.y, -hover, 0.0, "%s hip between the ground and the body centre" % leg.name)
	assert_lt(legs[0].position.z, legs[5].position.z, "front legs first (forward is -Z)")
	assert_lt(_part(vis, "Head").position.z, 0.0, "the head is at the front")
	assert_eq(_part(vis, "Stalk").get_parent(), _part(vis, "Head"), "the lure rides on the head")
	var mat := shape.model.get_materials()[0] as StandardMaterial3D
	assert_not_null(mat.emission_texture, "the bulb glows from the emission map")
	vis.animate(1.0, CreatureAI.Anim.IDLE, 0.0, 0.0, 0.0, DT)
	var day := mat.emission_energy_multiplier
	vis.animate(1.0, CreatureAI.Anim.IDLE, 1.0, 0.0, 0.0, DT)
	assert_gt(mat.emission_energy_multiplier, day * 2.0, "brighter at night")
	var tail := _part(vis, "Tail")
	_run(vis, CreatureAI.Anim.WALK, 10)
	assert_ne(tail.rotation.y, 0.0, "tail wags")


func test_mantis_hidden_is_a_real_rock_spire_and_bursts_out_on_ambush() -> void:
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	var t := _run(vis, CreatureAI.Anim.HIDDEN, 40)
	var spire := shape.get_spire()
	var real := FloraScatter.load_model_meshes(MantisShape.SPIRE_MODEL)
	assert_true(shape.is_disguised(), "hidden: disguised")
	assert_true(spire.visible, "the rock spire shows")
	assert_false(shape.model.root.visible, "the creature model is hidden")
	assert_eq(spire.mesh, real[MantisShape.SPIRE_VARIANT], "the same mesh as the badlands rock spires")
	assert_between(spire.scale.y, MantisShape.SPIRE_SCALE.x, MantisShape.SPIRE_SCALE.y, "as big as the smallest real spires")
	assert_eq(shape.get_live_chunks(), 0, "no rubble while it waits")
	t = _run(vis, CreatureAI.Anim.EMERGE, 2, t)
	assert_false(shape.is_disguised(), "ambush: the disguise breaks")
	assert_false(spire.visible, "the spire is gone")
	assert_true(shape.model.root.visible, "the creature shows")
	assert_eq(shape.get_live_chunks(), MantisShape.CHUNKS, "rock chunks fall away")
	assert_lt(shape.get_unfold(), 0.5, "still rising from its crouch")
	t = _run(vis, CreatureAI.Anim.EMERGE, 30, t)
	assert_gt(shape.get_unfold(), 0.9, "standing")
	var mat := shape.model.get_materials()[0] as StandardMaterial3D
	assert_gt(mat.emission_energy_multiplier, 1.0, "eyes lit")
	t = _run(vis, CreatureAI.Anim.IDLE, 90, t)
	assert_eq(shape.get_live_chunks(), 0, "the chunks are gone again")
	_run(vis, CreatureAI.Anim.HIDDEN, 60, t)
	assert_true(shape.is_disguised(), "settled back into a rock")
	assert_true(spire.visible, "the spire returns")
	assert_false(shape.model.root.visible)


func test_mantis_disguise_uses_the_environment_rock_spire_material() -> void:
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	assert_eq((shape.get_spire().material_override as ShaderMaterial).shader.resource_path, MantisShape.FLORA_SHADER,
		"without an environment: its own flora-shader stone")
	var env := FakeEnvironment.new()
	add_child_autofree(env)
	shape.use_environment(env)
	assert_eq(shape.get_spire().material_override, env.spire, "the real rock spires' shared material")


func test_a_mantis_seen_mid_fight_does_not_burst() -> void:
	# A late joiner whose first replicated anim is a chase sees the creature, not a burst.
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	_run(vis, CreatureAI.Anim.RUN, 2)
	assert_false(shape.is_disguised())
	assert_eq(shape.get_live_chunks(), 0)
	assert_gt(shape.get_unfold(), 0.9)


func test_mantis_walks_raises_and_strikes_with_its_scythes_feet_planted() -> void:
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	var t := _run(vis, CreatureAI.Anim.IDLE, 60)
	for i in 4:
		assert_lt(shape.get_foot_position(i).distance_to(shape.get_foot_rest(i)), 0.05, "foot %d planted standing" % i)
	var idle_arm := shape.get_arm_angle()
	t = _run(vis, CreatureAI.Anim.EMERGE, 30, t)
	var raised := shape.get_arm_angle()
	assert_gt(raised, idle_arm + 0.4, "scythes raised")
	t = _run(vis, CreatureAI.Anim.ATTACK, 8, t)
	assert_lt(shape.get_arm_angle(), raised - 1.0, "scythes slash down")
	var knee := _part(vis, "Leg0_Lower")
	var bends := {}
	for i in 16:
		t = _run(vis, CreatureAI.Anim.WALK, 2, t)
		bends[snappedf(knee.rotation.length(), 0.02)] = true
	assert_gt(bends.size(), 3, "knees bend as it walks")
	# Crouched (hiding), the body is low but the feet stay on the ground.
	_run(vis, CreatureAI.Anim.HIDDEN, 6, t)
	assert_lt(_part(vis, "Body").position.y, -0.2, "crouching")
	for i in 4:
		assert_lt(shape.get_foot_position(i).distance_to(shape.get_foot_rest(i)), 0.05, "foot %d planted crouched" % i)


func test_mantis_dies_collapsed_on_its_belly() -> void:
	var vis := _build("spire_mantis")
	var shape := vis.get_shape() as MantisShape
	var t := _run(vis, CreatureAI.Anim.IDLE, 20)
	vis.animate(t, CreatureAI.Anim.DEAD, 0.0, 0.0, 0.6, DT)
	assert_lt(_part(vis, "Body").position.y, -MantisShape.DEATH_DROP * 0.9, "dropped to the ground")
	assert_false(shape.is_disguised(), "a dead mantis never turns back into a rock")
	for i in 4:
		assert_gt(absf(shape.get_foot_position(i).x), absf(shape.get_foot_rest(i).x), "foot %d splayed out" % i)
	assert_almost_eq(shape.get_foot_position(0).y, shape.get_foot_rest(0).y, 0.05, "feet still on the ground")


func test_swarm_motes_are_bounded_glow_sprites() -> void:
	var vis := _build("glimmer_swarm")
	var shape := vis.get_shape() as SwarmShape
	var m := shape.get_mote_material()
	assert_not_null(m)
	assert_eq(m.shader.resource_path, SwarmShape.MOTE_SHADER)
	assert_lte(float(m.get_shader_parameter("max_pixels")), 32.0, "motes never grow big on screen (overdraw)")
	assert_gte(float(m.get_shader_parameter("min_pixels")), 2.0, "motes stay visible far away")
	vis.animate(1.0, CreatureAI.Anim.IDLE, 0.0, 0.0, 0.0, DT)
	var day := float(m.get_shader_parameter("energy"))
	vis.animate(1.1, CreatureAI.Anim.IDLE, 0.5, 0.0, 0.0, DT)
	var dusk := float(m.get_shader_parameter("energy"))
	vis.animate(1.2, CreatureAI.Anim.IDLE, 1.0, 0.0, 0.0, DT)
	assert_gt(dusk, day, "brighter at dusk")
	assert_gt(float(m.get_shader_parameter("energy")), dusk, "brightest at night")


func test_dying_creatures_collapse_to_the_ground_instead_of_shrinking() -> void:
	var vis := _build("drifter")
	var shape := vis.get_shape()
	shape.hover = Content.get_creature("drifter").params.get("hover", 0.0)
	_run(vis, CreatureAI.Anim.IDLE, 10)
	var alive_y := vis.root.position.y
	vis.animate(1.0, CreatureAI.Anim.DEAD, 0.0, 0.0, 0.6, DT)
	assert_almost_eq(vis.root.scale.x, 1.0, 0.01, "full size while it lies there")
	assert_lt(vis.root.position.y, alive_y - shape.hover * 0.5, "a floater falls toward the ground")
	assert_gt(absf(vis.root.rotation.z), 1.0, "on its side")
	vis.animate(1.1, CreatureAI.Anim.DEAD, 0.0, 0.0, 1.0, DT)
	assert_lt(vis.root.scale.x, 1.0, "sinks away at the very end")


func test_regional_pigment_is_local_to_each_animal() -> void:
	var one := _build("lantern_grazer")
	var two := _build("lantern_grazer")
	one.set_region("grove")
	two.set_region("badlands")
	var first := one.get_shape().model.get_materials()[0] as StandardMaterial3D
	var second := two.get_shape().model.get_materials()[0] as StandardMaterial3D
	assert_ne(first.albedo_color,second.albedo_color)
	assert_true(first.vertex_color_use_as_albedo)
	var body := one.get_shape().model.root.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	assert_true(bool(body.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR))
	one.set_region("unknown")
	assert_eq(first.albedo_color,Color.WHITE)


func test_grazer_folds_legs_and_returns_to_gait() -> void:
	var v := _build("lantern_grazer")
	_run(v,CreatureAI.Anim.SLEEP,50)
	assert_lt(v.root.position.y,-.11)
	_run(v,CreatureAI.Anim.GROOM,36)
	assert_gt(_part(v,"Head").rotation.y,.75)
	_run(v,CreatureAI.Anim.RUN,36)
	assert_gt(v.root.position.y,-.01)
	assert_lt(absf(_part(v,"Head").rotation.y),.01)
