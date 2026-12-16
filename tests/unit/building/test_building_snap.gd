extends GutTest
## Snapping math and the shelter grid (no world / physics needed).

const GROUND: float = 10.0

var svc: BuildService


func before_each() -> void:
	svc = BuildService.new()
	svc.height_provider = func(_x: float, _z: float) -> float: return GROUND
	add_child_autofree(svc)


func _at(x: float, y: float, z: float, yaw: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(x, y, z))


func _top() -> float:
	return GROUND + svc.config.foundation_terrain_offset


func test_foundation_snaps_to_grid_and_terrain() -> void:
	var t := svc.snap_transform("foundation", _at(5.1, 99.0, -3.2, 0.3))
	assert_eq(t.origin.x, 4.0)
	assert_eq(t.origin.z, -4.0)
	assert_almost_eq(t.origin.y, _top(), 0.001)
	assert_almost_eq(BuildService._yaw_of(t), 0.0, 0.001, "yaw snaps to 90 steps")


func test_yaw_snaps_to_90() -> void:
	var t := svc.snap_transform("ramp", _at(0, GROUND, 0, 1.4))
	assert_almost_eq(absf(BuildService._yaw_of(t)), PI / 2.0, 0.001)


func test_foundation_takes_neighbour_height() -> void:
	svc._register(1, "foundation", _at(0, 20.0, 0), "")
	var t := svc.snap_transform("foundation", _at(4.3, 0, 0.5))
	assert_eq(t.origin.x, 4.0)
	assert_almost_eq(t.origin.y, 20.0, 0.001, "neighbour height wins within 4.5 m")
	var far := svc.snap_transform("foundation", _at(12.0, 0, 0))
	assert_almost_eq(far.origin.y, _top(), 0.001, "far foundations use terrain")
	var diag := svc.snap_transform("foundation", _at(4.0, 0, 4.0))
	assert_almost_eq(diag.origin.y, _top(), 0.001, "diagonal neighbour is out of range")


func test_floor_and_roof_levels() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	var floor_low := svc.snap_transform("floor", _at(0.4, _top() + 0.2, 0.2))
	assert_almost_eq(floor_low.origin.y, _top() + 3.0, 0.001, "floors start at +3 m")
	var roof2 := svc.snap_transform("roof", _at(0, _top() + 6.4, 0))
	assert_almost_eq(roof2.origin.y, _top() + 6.0, 0.001)


func test_wall_snaps_to_cell_edges() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	var wz := svc.snap_transform("wall", _at(0.3, _top(), 1.7))
	assert_almost_eq(wz.origin.x, 0.0, 0.001)
	assert_almost_eq(wz.origin.z, 2.0, 0.001)
	assert_almost_eq(BuildService._yaw_of(wz), 0.0, 0.001)
	var wx := svc.snap_transform("door_wall", _at(-1.8, _top(), 0.4))
	assert_almost_eq(wx.origin.x, -2.0, 0.001)
	assert_almost_eq(wx.origin.z, 0.0, 0.001)
	assert_almost_eq(BuildService._yaw_of(wx), PI / 2.0, 0.001)
	assert_almost_eq(wx.origin.y, _top(), 0.001, "wall base sits on the foundation top")
	var upper := svc.snap_transform("wall", _at(0, _top() + 3.2, 2.0))
	assert_almost_eq(upper.origin.y, _top() + 3.0, 0.001)


func test_free_pieces_rotate_in_15_degree_steps_only() -> void:
	var t := svc.snap_transform("storage_crate", _at(1.23, 4.56, 7.89, deg_to_rad(37.0)))
	assert_eq(t.origin, Vector3(1.23, 4.56, 7.89))
	assert_almost_eq(rad_to_deg(BuildService._yaw_of(t)), 30.0, 0.01)


func test_snap_is_idempotent() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	for piece: String in ["foundation", "floor", "wall", "ramp", "roof"]:
		var a := svc.snap_transform(piece, _at(3.3, _top() + 1.0, 1.1, 0.7))
		var b := svc.snap_transform(piece, a)
		assert_true(a.origin.is_equal_approx(b.origin), "%s origin stable" % piece)


func test_shelter_grid() -> void:
	var y := _top()
	assert_false(svc.is_enclosed(Vector3(0, y + 1, 0)), "empty")
	svc._register(1, "foundation", _at(0, y, 0), "")
	assert_false(svc.is_enclosed(Vector3(0, y + 1, 0)), "no roof yet")
	svc._register(2, "roof", _at(0, y + 3.0, 0), "")
	assert_true(svc.is_enclosed(Vector3(0, y + 1, 0)), "foundation below + roof above")
	assert_true(svc.is_enclosed(Vector3(1.9, y + 1, -1.9)), "anywhere in the cell")
	assert_false(svc.is_enclosed(Vector3(4.1, y + 1, 0)), "next cell is outside")
	assert_false(svc.is_enclosed(Vector3(0, y + 4.0, 0)), "above the roof is outside")
	svc._unregister(2)
	assert_false(svc.is_enclosed(Vector3(0, y + 1, 0)), "roof removed")


func test_slot_registry_blocks_duplicates() -> void:
	svc._register(1, "wall", _at(0, 0, 2), "")
	assert_true(svc._slots.has(svc._slot_key("door_wall", _at(0, 0, 2))), "wall and door wall share a slot")
	svc._unregister(1)
	assert_false(svc._slots.has(svc._slot_key("wall", _at(0, 0, 2))))


func test_window_wall_snaps_and_stacks_like_a_wall() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	var w := svc.snap_transform("window_wall", _at(0.3, _top(), 1.7))
	assert_almost_eq(w.origin.z, 2.0, 0.001)
	assert_almost_eq(w.origin.y, _top(), 0.001)
	var piece := (load(Content.get_build_piece("window_wall").scene_path) as PackedScene).instantiate() as StructurePiece
	add_child_autofree(piece)
	assert_eq(piece.kind, StructurePiece.Kind.WINDOW_WALL)
	var shapes := 0
	for c: Node in piece.get_children():
		if c is CollisionShape3D:
			shapes += 1
	assert_eq(shapes, 1, "one solid collider: glass blocks like a wall")


func test_extend_edges_and_keep_center_for_stacking() -> void:
	var center := Vector3(4, 10, 4)
	for axis: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.BACK, Vector3.FORWARD]:
		assert_eq(BuildPlacer.extend_edge(center + 1.9 * axis, center, 4.0), center + axis * 4.0)
	assert_eq(BuildPlacer.extend_edge(center, center, 4.0), center)


func test_opaque_walls_share_a_single_surface() -> void:
	var meshes: Array[Mesh] = []
	for i in 2:
		var piece := StructurePiece.new()
		piece.kind = StructurePiece.Kind.WALL
		add_child_autofree(piece)
		var hull := piece.get_node("Hull") as MeshInstance3D
		assert_eq(hull.mesh.get_surface_count(), 1)
		meshes.append(hull.mesh)
	assert_same(meshes[0], meshes[1])


func test_glass_structure_shelter_and_slot_rules() -> void:
	var y := _top()
	var roof := _at(0, y + svc.config.level_height, 0)
	var wall := _at(0, y, 2)
	svc._register(1, "foundation", _at(0, y, 0), "")
	svc._register(2, "skylight", roof, "")
	svc._register(3, "panorama", wall, "")
	assert_true(svc.is_enclosed(Vector3(0, y + 1.0, 0)))
	assert_eq(svc.objective_count("roof"), 1)
	assert_eq(svc.objective_count("wall"), 1)
	assert_eq(svc._slot_key("skylight", roof), svc._slot_key("roof", roof))
	assert_eq(svc._slot_key("panorama", wall), svc._slot_key("door_wall", wall))
	for piece: String in ["skylight", "panorama"]:
		var def := Content.get_build_piece(piece)
		var root := (load(def.scene_path) as PackedScene).instantiate() as StructurePiece
		add_child_autofree(root)
		assert_true(root.has_node("Hull"))
		assert_eq(root.find_children("*", "CollisionShape3D", false, false).size(), 1)
		assert_eq(root.find_children("*", "MeshInstance3D", false, false).size(), 2)


func test_interior_pieces_have_preview_bounds_and_solids() -> void:
	for id: String in ["pot", "field_desk", "supply_shelf", "sunset_print", "specimen_case", "sleeping_cot"]:
		var def := Content.get_build_piece(id)
		var root := (load(def.scene_path) as PackedScene).instantiate() as StaticBody3D
		add_child_autofree(root)
		var collider := root.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
		var shape := collider.shape as BoxShape3D
		assert_eq(svc._get_bounds(id).size, shape.size)
		assert_eq(svc._get_bounds(id).get_center(), collider.position)
