extends GutTest
## First-person hands (Viewmodel): item -> animation profile mapping, the gloved arms and their grips,
## use/hold/equip motions returning to rest, viewmodel materials, and the hit landing with the strike.

const EPS := 0.002
const EXPECTED := {
	"pickaxe": "pickaxe", "mining_drill": "drill", "survival_knife": "knife", "scanner": "scanner",
	"build_tool": "build_tool", "ration_bar": "food", "water_pouch": "consumable", "medkit": "food",
	"copper_ore": "generic", "o2_tank": "carry",
}

var config: ViewmodelConfig


func before_each() -> void:
	config = ViewmodelConfig.load_default()


func _vm() -> Viewmodel:
	var vm := Viewmodel.new(config)
	add_child_autofree(vm)
	vm.set_process(false)
	vm.set_motion(0.0, 0.0, false, 0.0)   # no idle sway, so rest is exact
	return vm


func _hold(vm: Viewmodel, id: String) -> ItemDef:
	var def := Content.get_item(id)
	vm.set_item(def, HeldItemModels.build(def))
	return def


func _settle(vm: Viewmodel, seconds: float = 2.0) -> void:
	var t := 0.0
	while t < seconds:
		vm.advance(0.02)
		t += 0.02


func _assert_at_rest(vm: Viewmodel, msg: String) -> void:
	var rest := vm.get_rest_transform()
	var now := vm.get_rig().transform
	assert_lt(now.origin.distance_to(rest.origin), EPS, "%s: back at the rest position" % msg)
	assert_lt((now.basis.get_rotation_quaternion().inverse() * rest.basis.get_rotation_quaternion()).get_angle(),
		EPS * 5.0, "%s: back at the rest rotation" % msg)


# --- data ------------------------------------------------------------------------------------------

func test_each_item_kind_resolves_to_its_animation() -> void:
	for id: String in EXPECTED:
		var def := Content.get_item(id)
		assert_not_null(def, id)
		if def != null:
			assert_eq(config.resolve_id(def), str(EXPECTED[id]), "%s animation profile" % id)
	assert_eq(config.resolve_id(null), config.default_profile)


func test_every_item_resolves_to_an_existing_profile() -> void:
	for id: String in Content.items:
		assert_not_null(config.resolve(Content.get_item(id)), "%s has a profile" % id)
	for table: Dictionary in [config.item_profiles, config.tool_kind_profiles, config.category_profiles]:
		for k: Variant in table:
			assert_not_null(config.get_profile(str(table[k])), "mapped profile %s exists" % table[k])


func test_use_motions_start_and_end_at_rest_and_fit_the_use_interval() -> void:
	for p: ViewmodelProfile in config.profiles:
		if not p.has_use_motion():
			continue
		var n := p.key_times.size()
		assert_eq(p.key_times[0], 0.0, "%s first key at 0" % p.id)
		assert_eq(p.key_times[n - 1], 1.0, "%s last key at 1" % p.id)
		for i in range(1, n):
			assert_gt(p.key_times[i], p.key_times[i - 1], "%s keys ascend" % p.id)
		assert_eq(p.key_positions[0], Vector3.ZERO, "%s starts at rest" % p.id)
		assert_eq(p.key_positions[n - 1], Vector3.ZERO, "%s ends at rest (position)" % p.id)
		assert_eq(p.key_rotations[n - 1], Vector3.ZERO, "%s ends at rest (rotation)" % p.id)
		assert_eq(p.sample_use(0.0), Transform3D.IDENTITY)
		assert_eq(p.sample_use(1.0), Transform3D.IDENTITY)
		assert_true(p.sample_use(0.999).origin.length() < 0.01, "%s eases back in" % p.id)
	for id: String in ["pickaxe", "survival_knife", "build_tool"]:
		var def := Content.get_item(id)
		var p := config.resolve(def)
		assert_lte(p.use_time, def.use_interval + 0.001, "%s motion fits its use interval" % id)
		assert_lt(p.hit_delay(), def.use_interval, "%s hit lands before the next use" % id)


func test_strike_profiles_have_a_real_wind_up() -> void:
	var pick := config.get_profile("pickaxe")
	assert_gt(pick.hit_delay(), 0.1, "the pick lands after a wind-up")
	var wind := pick.sample_use(pick.hit_fraction * 0.8)
	var strike := pick.sample_use(pick.hit_fraction)
	assert_gt(wind.origin.y, strike.origin.y, "wound up above the strike")
	assert_gt(wind.basis.get_euler().x, 0.3, "head tipped back overhead")
	assert_lt(strike.basis.get_euler().x, -0.2, "and brought down")
	var knife := config.get_profile("knife")
	var a := knife.sample_use(0.25).origin.x
	var b := knife.sample_use(knife.hit_fraction).origin.x
	assert_gt(a - b, 0.15, "knife slashes across, right to left")


# --- hands -----------------------------------------------------------------------------------------

func test_gloved_arms_load_with_finger_bones() -> void:
	var vm := _vm()
	var right := vm.get_right_arm()
	var left := vm.get_left_arm()
	assert_not_null(right, "right arm loaded")
	assert_not_null(left, "left arm loaded")
	assert_eq(right.get_finger_bone_count(), 14, "4 fingers x 3 + thumb x 2")
	assert_eq(left.get_finger_bone_count(), 14)
	assert_false(vm.visible, "hidden with nothing held")


func test_arm_stays_light() -> void:
	var vm := _vm()
	var tris := 0
	for arm: ViewmodelArm in [vm.get_right_arm(), vm.get_left_arm()]:
		for mi: MeshInstance3D in arm.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				tris += (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	assert_between(tris, 500, 7200, "both arms under the integrated-GPU budget")


func test_item_hangs_in_the_right_fist_and_pickaxe_uses_both_hands() -> void:
	var vm := _vm()
	_hold(vm, "pickaxe")
	var model := vm.get_held_model()
	assert_true(vm.visible)
	assert_true(vm.get_right_arm().get_grip().is_ancestor_of(model), "item is attached to the right grip")
	assert_true(vm.get_left_arm().visible, "pickaxe is two-handed")
	_settle(vm)
	# The left fist sits on the handle where the profile puts it.
	var item: Transform3D = vm.get_rig().transform * vm.get_right_arm().get_grip().transform * (model.get_parent() as Node3D).transform
	var expected: Vector3 = (item * vm.profile.left_grip).origin
	assert_lt(vm.get_left_arm().transform.origin.distance_to(expected), EPS, "left fist on the handle")
	_hold(vm, "scanner")
	assert_false(vm.get_left_arm().visible, "scanner is one-handed")
	_hold(vm, "mining_drill")
	assert_true(vm.get_left_arm().visible, "drill is two-handed")
	vm.set_item(null, null)
	assert_false(vm.visible, "empty hand hides the hands")


func test_fingers_curl_round_the_handle() -> void:
	var vm := _vm()
	var arm := vm.get_right_arm()
	var sk := arm.get_skeleton()
	var tip := sk.find_bone("Index3_R")
	arm.set_curl(0.0)
	var closed := sk.get_bone_global_pose(tip).origin
	assert_lt(closed.distance_to(sk.get_bone_global_rest(tip).origin), EPS, "zero curl = the modelled fist")
	arm.set_curl(-0.5)
	var open := sk.get_bone_global_pose(tip).origin
	assert_gt(Vector2(open.x, open.z).length(), Vector2(closed.x, closed.z).length(), "opening moves the fingertip off the handle")
	assert_almost_eq(open.y, closed.y, EPS, "fingers turn about the handle axis")


func test_wrist_bend_keeps_the_fist_in_place() -> void:
	var vm := _vm()
	var arm := vm.get_right_arm()
	var sk := arm.get_skeleton()
	var index := sk.find_bone("Index1_R")
	var before := sk.get_bone_global_pose(index).origin
	var wrist := arm.get_wrist_position()
	arm.aim_forearm(Vector3(0.0, -1.0, 1.0), 1.0)
	assert_lt(sk.get_bone_global_pose(index).origin.distance_to(before), EPS, "fingers don't move")
	assert_lt(arm.get_wrist_position().distance_to(wrist), EPS, "wrist stays put")
	assert_lt(arm.get_elbow_position().y, wrist.y - 0.1, "forearm swung down toward the elbow")


func test_cuff_takes_the_suit_colour_and_materials_use_the_viewmodel_fov() -> void:
	var vm := _vm()
	var blue := SuitPalette.color("blue")
	vm.set_suit_color(blue)
	assert_eq(vm.get_right_arm().get_accent(), blue)
	assert_eq(vm.get_left_arm().get_accent(), blue)
	_hold(vm, "scanner")
	var checked := 0
	for mi: MeshInstance3D in vm.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m != null:
				assert_true(m.use_fov_override and m.use_z_clip_scale, "%s draws as viewmodel" % mi.name)
				assert_eq(m.fov_override, config.fov)
				checked += 1
		assert_eq(mi.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_gt(checked, 4)


# --- motion ----------------------------------------------------------------------------------------

func test_equip_raises_from_below() -> void:
	var vm := _vm()
	_hold(vm, "pickaxe")
	vm.advance(0.01)
	assert_true(vm.is_equipping())
	assert_lt(vm.get_rig().transform.origin.y, vm.get_rest_transform().origin.y - 0.1, "starts low")
	_settle(vm)
	_assert_at_rest(vm, "equip")


func test_use_motions_return_to_rest() -> void:
	for id: String in ["pickaxe", "survival_knife", "build_tool", "copper_ore"]:
		var vm := _vm()
		_hold(vm, id)
		_settle(vm)
		var delay := vm.play_use()
		assert_true(vm.is_using(), "%s plays a use motion" % id)
		assert_almost_eq(delay, vm.profile.hit_delay(), 0.0001)
		vm.advance(vm.profile.use_time * 0.5)
		assert_gt(vm.get_rig().transform.origin.distance_to(vm.get_rest_transform().origin), 0.01, "%s moves" % id)
		_settle(vm)
		assert_false(vm.is_using())
		_assert_at_rest(vm, id)


func test_repeated_mining_restarts_cleanly() -> void:
	var vm := _vm()
	_hold(vm, "pickaxe")
	_settle(vm)
	for i in 4:
		vm.play_use()
		vm.advance(Content.get_item("pickaxe").use_interval * 0.7)
	_settle(vm)
	_assert_at_rest(vm, "after four quick swings")


func test_consumable_goes_to_the_visor_on_consume_only() -> void:
	var vm := _vm()
	_hold(vm, "ration_bar")
	_settle(vm)
	assert_eq(vm.play_use(), 0.0, "primary doesn't eat")
	assert_false(vm.is_using())
	var delay := vm.play_consume()
	assert_gt(delay, 0.0, "eaten when it reaches the visor")
	vm.advance(delay)
	var at := vm.get_rig().transform.origin
	var rest := vm.get_rest_transform().origin
	assert_gt(at.y, rest.y + 0.05, "raised")
	assert_gt(at.z, rest.z + 0.05, "toward the helmet")
	assert_lt(at.x, rest.x - 0.05, "toward the middle")
	_settle(vm)
	_assert_at_rest(vm, "consume")


func test_scanner_and_drill_push_forward_while_held() -> void:
	for id: String in ["scanner", "mining_drill"]:
		var vm := _vm()
		_hold(vm, id)
		_settle(vm)
		vm.primary_held = true
		vm.working = true
		_settle(vm, 1.0)
		assert_almost_eq(vm.get_hold(), 1.0, 0.001, "%s fully held" % id)
		var a := vm.get_rig().transform.origin
		assert_lt(a.z, vm.get_rest_transform().origin.z - 0.05, "%s pushed forward" % id)
		vm.advance(0.013)
		assert_ne(vm.get_rig().transform.origin, a, "%s vibrates" % id)
		vm.primary_held = false
		_settle(vm)
		_assert_at_rest(vm, "%s released" % id)
	var scan := _vm()
	_hold(scan, "scanner")
	_settle(scan)
	scan.primary_held = true
	_settle(scan, 1.0)
	assert_gt(scan.get_rig().transform.origin.y, scan.get_rest_transform().origin.y + 0.03, "scanner held up")


func test_build_tool_raises_while_placing() -> void:
	var vm := _vm()
	_hold(vm, "build_tool")
	_settle(vm)
	vm.primary_held = true
	_settle(vm, 0.5)
	assert_eq(vm.get_hold(), 0.0, "primary alone doesn't hold the build tool")
	vm.placing = true
	_settle(vm, 1.0)
	assert_almost_eq(vm.get_hold(), 1.0, 0.001, "raised to aim while placing")
	vm.placing = false
	vm.primary_held = false
	_settle(vm)
	_assert_at_rest(vm, "build tool")


func test_sprint_lowers_and_walk_bobs() -> void:
	var vm := _vm()
	_hold(vm, "pickaxe")
	_settle(vm)
	var rest := vm.get_rest_transform().origin
	vm.set_motion(0.0, 0.0, true, 1.0)
	_settle(vm, 1.5)
	assert_lt(vm.get_rig().transform.origin.y, rest.y - 0.05, "lowered while sprinting")
	vm.set_motion(PI * 0.5, 1.0, false, 1.0)
	_settle(vm, 1.5)
	var y_mid := vm.get_rig().transform.origin.y
	vm.set_motion(0.0, 1.0, false, 1.0)
	vm.advance(0.0)
	assert_ne(vm.get_rig().transform.origin.y, y_mid, "bob moves with the stride")


func test_wrist_boot_joins_glove_and_sleeve_at_full_bend() -> void:
	var vm := _vm()
	for arm: ViewmodelArm in [vm.get_right_arm(), vm.get_left_arm()]:
		var mesh := arm.find_children("Arm*Mesh", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var shared := 0
		for s in mesh.mesh.get_surface_count():
			var weights: PackedFloat32Array = mesh.mesh.surface_get_arrays(s)[Mesh.ARRAY_WEIGHTS]
			for w: float in weights:
				if w > 0.2 and w < 0.8:
					shared += 1
		assert_gt(shared, 100, "joints blend between bones instead of being separate rigid pieces")


func test_every_item_has_a_fitted_grip() -> void:
	var grips := ViewmodelGrips.load_default()
	for id: String in Content.items:
		var def := Content.get_item(id)
		var fit: Dictionary = grips.fits.get(Viewmodel._grip_id(def), {})
		assert_eq((fit.get("right", PackedFloat32Array()) as PackedFloat32Array).size(), 5,
			"%s is fitted (run tools/fit_grips.tscn)" % id)
		assert_eq(fit.has("mount"), config.resolve(def).hold_style != "", "%s seat matches its hold style" % id)


func test_held_items_rest_on_the_glove_without_sinking_in() -> void:
	var vm := _vm()
	for id: String in ["medkit", "ration_bar", "water_pouch", "copper_ore", "scanner", "survival_knife"]:
		_hold(vm, id)
		_settle(vm)
		var model := vm.get_held_model()
		var shapes := HandProbe.shapes_of(model)
		var arm := vm.get_right_arm()
		var to_item := model.global_transform.affine_inverse() * arm.global_transform
		var deepest := 0.0
		for v: Vector3 in HandProbe.skinned(arm)[0]:
			deepest = maxf(deepest, HandProbe.sink(shapes, to_item * v))
		assert_lt(deepest, 0.007, "%s sinks %.1f mm into the glove" % [id, deepest * 1000.0])


func test_an_item_without_a_fit_is_still_held() -> void:
	var vm := _vm()
	vm._grips = ViewmodelGrips.new()
	_hold(vm, "stone")
	var box := vm._mount.transform * ViewmodelGrips.bounds_of(vm.get_held_model())
	assert_almost_eq(box.end.x, ViewmodelGrips.PALM_X, 0.001, "touching the palm")
	assert_almost_eq(box.get_center().z, ViewmodelGrips.PALM_Z, 0.001)


func test_hands_make_room_for_the_ground_and_walls() -> void:
	var camera := Camera3D.new()
	add_child_autofree(camera)
	var vm := Viewmodel.new(config)
	camera.add_child(vm)
	vm.set_process(false)
	vm.set_motion(0, 0, false, 0)
	_hold(vm, "scanner")
	_settle(vm)
	var rest := vm.get_rig().position
	camera.rotation.x = -1.4
	vm.advance(0.016)
	assert_between(vm.get_rig().position.y, rest.y - 0.025, rest.y)
	_settle(vm)
	assert_lt(vm.get_rig().position.y, rest.y - 0.05)
	camera.rotation.x = 0.0
	vm.surface_distance = 0.24
	_settle(vm)
	assert_lt(vm.get_rig().position.y, rest.y - 0.04)
	vm.surface_distance = INF
	_settle(vm)
	_assert_at_rest(vm, "back in the open")


func test_cold_slot_changes_keep_the_last_grip_and_discard_stale_loads() -> void:
	var vm := _vm()
	for id: String in ["water_pouch","ration_bar","o2_tank","scanner"]:
		vm.equip(Content.get_item(id))
	var grip := vm.get_held_model()
	assert_true(grip.visible)
	for i in 90:
		vm._warm_next()
		if vm._requests.is_empty():
			break
		await get_tree().process_frame
	assert_true(vm._requests.is_empty())
	assert_same(grip,vm.get_held_model())
	assert_true(grip.has_node("Model"))
	assert_eq(vm._prepared.size(),1)
	assert_eq(vm.item_def.id,"scanner")


func test_jump_lag_respects_reduced_camera_motion() -> void:
	var vm := _vm()
	_hold(vm,"scanner")
	vm.set_motion(0.0,0.0,false,1.0)
	vm.vertical_speed = 7.0
	_settle(vm)
	assert_lt(vm._lift,-0.01)
	vm.set_motion(0.0,0.0,false,0.0)
	vm.advance(.01)
	assert_true(vm.get_rig().transform.is_equal_approx(vm.get_rest_transform()))
	vm.vertical_speed = 0.0
	vm.landing = 1.0
	_settle(vm)
	assert_gt(vm._lift,0.01)


func test_reach_from_empty_hand_and_release() -> void:
	var vm := _vm()
	vm.gesture("gather")
	vm.advance(0.19)
	assert_true(vm.visible)
	assert_true(vm.get_left_arm().visible)
	assert_false(vm.get_rig().visible)
	var extended := vm.get_left_arm().position.z
	vm.advance(0.1)
	assert_gt(vm.get_left_arm().position.z,extended)
	vm.advance(0.4)
	assert_false(vm.visible)


func test_tap_restores_two_handed_hold_and_switch_cancels() -> void:
	var vm := _vm()
	_hold(vm,"mining_drill")
	_settle(vm)
	var original := vm.get_left_arm().transform
	vm.gesture("tap")
	vm.advance(.21)
	assert_gt(vm.get_left_arm().position.distance_to(original.origin),0.05)
	assert_gt(vm.get_left_arm()._index_extension,0.6)
	_settle(vm)
	assert_true(original.is_equal_approx(vm.get_left_arm().transform))
	assert_eq(vm.get_left_arm()._index_extension,0.0)
	vm.gesture("crate")
	vm.advance(.21)
	_hold(vm,"scanner")
	assert_false(vm.get_left_arm().visible)
	assert_true(vm.get_rig().visible)
	assert_eq(vm._gesture,"")


func test_swing_has_priority_over_an_unfinished_reach() -> void:
	var vm := _vm()
	_hold(vm,"pickaxe")
	_settle(vm)
	vm.gesture("crate")
	vm.advance(0.19)
	vm.play_use()
	assert_true(vm.is_using())
	assert_eq(vm._gesture,"")
	assert_true(vm.get_left_arm().visible)
