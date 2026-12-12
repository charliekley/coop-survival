extends GutTest
## The rigged TRELLIS spacesuit other players see: skeleton, size, accent colour, walk pose.

const EXPECTED_HEIGHT := 1.85
const HEIGHT_TOLERANCE := 0.05


func _model() -> AstronautModel:
	var m := AstronautModel.new()
	add_child_autofree(m)
	m.setup("local:someone")
	return m


func _mesh(m: AstronautModel) -> MeshInstance3D:
	return m.find_children("*", "MeshInstance3D", true, false).filter(
		func(n: Node) -> bool: return (n as MeshInstance3D).skin != null)[0]


func test_model_has_humanoid_skeleton() -> void:
	var sk := _model().get_skeleton()
	assert_not_null(sk, "suit has a skeleton")
	for bone: String in AstronautModel.BONES:
		assert_gt(sk.find_bone(bone), -1, "bone %s" % bone)


func test_model_height_and_feet_on_ground() -> void:
	var m := _model()
	var aabb := _mesh(m).mesh.get_aabb()
	assert_almost_eq(aabb.size.y, EXPECTED_HEIGHT, HEIGHT_TOLERANCE, "suit as tall as the old avatar")
	assert_almost_eq(aabb.position.y, 0.0, 0.01, "boots on the ground")
	# Faces -Z like every Godot node: the toes point forward.
	var sk := m.get_skeleton()
	var foot := sk.get_bone_global_rest(sk.find_bone("Foot_R"))
	assert_lt(foot.basis.y.z, -0.5, "feet point to -Z")
	assert_gt(foot.origin.x, 0.0, "right foot on +X")


func test_mesh_budget() -> void:
	var mesh := _mesh(_model()).mesh
	var tris := 0
	for s in mesh.get_surface_count():
		tris += mesh.surface_get_array_index_len(s) / 3
	assert_lt(tris, 8000, "under the triangle budget")


func test_accent_colour_applies() -> void:
	var m := _model()
	assert_eq(m.get_material().get_shader_parameter("accent_color"), SuitPalette.color("orange"))
	assert_not_null(m.get_material().get_shader_parameter("albedo_tex"), "suit texture wired")
	assert_not_null(m.get_material().get_shader_parameter("mask_tex"), "accent mask wired")
	m.set_suit_color("blue")
	assert_eq(m.suit_color_id, "blue")
	assert_eq(m.get_material().get_shader_parameter("accent_color"), SuitPalette.color("blue"))
	m.set_suit_color("not_a_colour")
	assert_eq(m.suit_color_id, SuitPalette.DEFAULT_ID, "unknown ids fall back to the default")
	assert_eq(_mesh(m).material_override, m.get_material(), "suit drawn with the accent shader")


func test_walk_swings_legs_and_keeps_a_foot_down() -> void:
	var m := _model()
	var sk := m.get_skeleton()
	var foot_l := sk.find_bone("Foot_L")
	var foot_r := sk.find_bone("Foot_R")
	var rest_y := sk.get_bone_global_pose(foot_l).origin.y
	m.animate(PI * 0.5, 1.0, 0.0)
	var l := sk.get_bone_global_pose(foot_l).origin
	var r := sk.get_bone_global_pose(foot_r).origin
	assert_gt(absf(l.z - r.z), 0.3, "legs spread front to back")
	assert_almost_eq(minf(l.y, r.y), rest_y, 0.04, "the stance foot stays on the ground")


func test_arms_hang_lower_than_the_a_pose() -> void:
	var sk := _model().get_skeleton()
	var hand := sk.find_bone("Hand_R")
	assert_lt(sk.get_bone_global_pose(hand).origin.x, sk.get_bone_global_rest(hand).origin.x - 0.1,
		"right hand closer to the body than in the A-pose")


func test_suit_palette() -> void:
	assert_eq(SuitPalette.IDS.size(), SuitPalette.COLORS.size())
	assert_true(SuitPalette.is_valid(SuitPalette.DEFAULT_ID))
	assert_false(SuitPalette.is_valid("chartreuse"))
	assert_true(SuitPalette.is_valid(SuitPalette.id_for_key("local:someone")))


func test_settings_panel_suit_colour_option() -> void:
	var panel := SettingsPanel.new()
	add_child_autofree(panel)
	await wait_physics_frames(1)
	var old: Variant = Settings.get_value("suit_color")
	var opt := panel.get_suit_color_option()
	assert_eq(opt.item_count, SuitPalette.IDS.size(), "one entry per palette colour")
	opt.select(SuitPalette.IDS.find("purple"))
	opt.item_selected.emit(SuitPalette.IDS.find("purple"))
	assert_eq(str(Settings.get_value("suit_color")), "purple")
	assert_eq(PlayerService.local_suit_color_setting(), "purple")
	Settings.set_value("suit_color", old)


func _hand_pos(m: AstronautModel) -> Vector3:
	return m.get_hand().position


func test_use_animations_move_the_right_arm() -> void:
	var m := _model()
	m.set_holding(true)
	var rest := _hand_pos(m)
	m.set_use("strike", 0.42)
	assert_eq(m.get_use_kind(), "strike")
	assert_gt(_hand_pos(m).y, rest.y + 0.3, "overhead strike lifts the hand above the held pose")
	m.set_use("strike", 0.58)
	assert_lt(_hand_pos(m).y, _hand_pos(m).y + 1.0)
	var low := _hand_pos(m)
	m.set_use("slash", 0.55)
	assert_ne(_hand_pos(m), low, "slash sweeps elsewhere")
	m.set_use("consume", 0.5)
	var visor := _hand_pos(m)
	assert_gt(visor.y, rest.y, "consume raises the hand toward the helmet")
	m.set_use("hold", 0.0)
	assert_eq(m.get_use_kind(), "hold")
	assert_lt(_hand_pos(m).z, rest.z, "held-out tool is further forward")
	m.set_use("", 0.0)
	assert_eq(m.get_use_kind(), "", "back to idle")
	assert_almost_eq(_hand_pos(m).distance_to(rest), 0.0, 0.001)
