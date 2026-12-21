extends GutTest
## Triangular tiles, diagonal walls, railings and interior partitions (no world needed).

const GROUND: float = 10.0

var svc: BuildService


func before_each() -> void:
	svc = BuildService.new()
	svc.height_provider = func(_x: float, _z: float) -> float: return GROUND
	add_child_autofree(svc)


func _at(x: float, y: float, z: float, yaw_deg: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, y, z))


func _top() -> float:
	return GROUND + svc.config.foundation_terrain_offset


func _make(id: String) -> StructurePiece:
	var piece := (load(Content.get_build_piece(id).scene_path) as PackedScene).instantiate() as StructurePiece
	add_child_autofree(piece)
	return piece


func test_quarters_match_the_model_at_every_turn() -> void:
	# The registry's idea of a half tile must be the shape the player stands on.
	var piece := _make("tri_foundation")
	var hull := piece.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
	var points := (hull.shape as ConvexPolygonShape3D).points
	var center := Vector3.ZERO
	for p: Vector3 in points:
		center += p / float(points.size())
	for turns in 4:
		var xf := _at(8, _top(), -4, turns * 90.0)
		var quarters := svc._tile_quarters("tri_foundation", xf)
		var c := xf * center
		assert_ne(quarters & (1 << svc._quarter_of(c + Vector3(0.1, 0, 0.05))), 0, "turn %d" % turns)
		var opposite := svc._tile_quarters("tri_foundation", _at(8, _top(), -4, turns * 90.0 + 180.0))
		assert_eq(quarters & opposite, 0)
		assert_eq(quarters | opposite, BuildService.ALL_QUARTERS)


func test_two_halves_share_a_cell_and_nothing_else_fits() -> void:
	var first := svc.snap_transform("tri_foundation", _at(0.3, 0, 0.4, 85.0))
	assert_almost_eq(BuildService._yaw_of(first), PI / 2.0, 0.001)
	svc._register(1, "tri_foundation", first, "")
	assert_true(svc._is_slot_taken("foundation", _at(0, _top(), 0)), "no whole tile over a half")
	assert_true(svc._is_slot_taken("tri_foundation", _at(0, _top(), 0)), "no overlapping half")
	for yaw: float in [0.0, 90.0, 180.0, 270.0]:
		var second := svc.snap_transform("tri_foundation", _at(0.3, 0, 0.4, yaw))
		assert_almost_eq(absf(angle_difference(BuildService._yaw_of(second), PI / 2.0)), PI, 0.001, "the free half")
		assert_false(svc._is_slot_taken("tri_foundation", second))
	svc._register(2, "tri_foundation", _at(0, _top(), 0, -90.0), "")
	assert_true(svc._is_slot_taken("tri_foundation", svc.snap_transform("tri_foundation", _at(0, 0, 0))))
	svc._unregister(1)
	assert_true(svc._is_slot_taken("foundation", _at(0, _top(), 0)))
	svc._unregister(2)
	assert_false(svc._is_slot_taken("foundation", _at(0, _top(), 0)))
	assert_true(svc._slots.is_empty(), "no slot leaks")


func test_whole_tile_blocks_both_halves() -> void:
	svc._register(1, "roof", _at(0, _top() + 3.0, 0), "")
	for yaw: float in [0.0, 90.0, 180.0, 270.0]:
		assert_true(svc._is_slot_taken("tri_roof", _at(0, _top() + 3.0, 0, yaw)))


func test_square_neighbours_take_a_triangles_height() -> void:
	svc._register(1, "tri_foundation", _at(0, 20.0, 0), "")
	assert_almost_eq(svc.snap_transform("foundation", _at(4.2, 0, 0)).origin.y, 20.0, 0.001)
	assert_almost_eq(svc.snap_transform("tri_floor", _at(0, 22.6, 0)).origin.y, 23.0, 0.001)
	assert_almost_eq(svc.snap_transform("wall", _at(-1.9, 20.1, 0)).origin.y, 20.0, 0.001)


func test_diagonal_wall_closes_the_long_side_however_it_is_turned() -> void:
	for turns in 4:
		var tile := _at(4, _top(), 4, turns * 90.0)
		svc._register(1, "tri_foundation", tile, "")
		var corners := StructurePiece.half_tile_corners(4.0, 0.0)
		var ends: Array[Vector3] = [tile * Vector3(corners[1].x, 0, corners[1].y), tile * Vector3(corners[2].x, 0, corners[2].y)]
		for yaw: float in [0.0, 90.0, 45.0, 135.0, -45.0]:
			var wall := svc.snap_transform("angled_wall", _at(3.2, _top() + 0.4, 4.9, yaw))
			var reach := svc.config.edge_span(true) / 2.0
			var a := wall * Vector3(reach, 0, 0)
			var b := wall * Vector3(-reach, 0, 0)
			assert_true((a.distance_to(ends[0]) < 0.01 and b.distance_to(ends[1]) < 0.01)
				or (a.distance_to(ends[1]) < 0.01 and b.distance_to(ends[0]) < 0.01), "turn %d yaw %d" % [turns, yaw])
		svc._unregister(1)


func test_diagonal_wall_turns_freely_over_a_whole_tile() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	var a := svc.snap_transform("angled_wall", _at(0.4, _top(), 0, 0.0))
	var b := svc.snap_transform("angled_wall", _at(0.4, _top(), 0, 90.0))
	assert_almost_eq(absf(angle_difference(BuildService._yaw_of(a), BuildService._yaw_of(b))), PI / 2.0, 0.001)
	assert_eq(svc._slot_key("angled_wall", a), svc._slot_key("angled_wall", b), "crossing diagonals are refused")


func test_partitions_use_edges_and_the_middle_of_a_tile() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	var middle := svc.snap_transform("partition", _at(0.3, _top(), 0.4))
	assert_true(middle.origin.is_equal_approx(Vector3(0, _top(), 0)))
	assert_almost_eq(BuildService._yaw_of(middle), 0.0, 0.001)
	var turned := svc.snap_transform("partition_door", _at(0.3, _top(), 0.4, 90.0))
	assert_almost_eq(BuildService._yaw_of(turned), PI / 2.0, 0.001)
	assert_eq(svc._slot_key("partition", middle), svc._slot_key("partition_door", turned))
	var edge := svc.snap_transform("divider", _at(0.3, _top(), 1.8))
	assert_true(edge.origin.is_equal_approx(Vector3(0, _top(), 2)))
	assert_eq(svc._slot_key("divider", edge), svc._slot_key("wall", _at(0, _top(), 2)), "shares the wall's place")


func test_floor_bound_pieces_need_a_tile_under_both_ends() -> void:
	assert_false(svc._stands_on_floor("railing", _at(0, _top(), 2)))
	svc._register(1, "tri_foundation", _at(0, _top(), 0), "")
	assert_true(svc._stands_on_floor("railing", _at(0, _top(), -2)), "along a short side")
	assert_false(svc._stands_on_floor("railing", _at(0, _top(), 2)), "over the missing half")
	assert_true(svc._stands_on_floor("angled_railing", svc.snap_transform("angled_railing", _at(0, _top(), 0))))
	assert_false(svc._stands_on_floor("partition", _at(0, _top(), 0)), "one end would hang in the air")
	svc._register(2, "tri_foundation", _at(0, _top(), 0, 180.0), "")
	assert_true(svc._stands_on_floor("partition", _at(0, _top(), 0)))
	assert_false(svc._stands_on_floor("partition", _at(0, _top() + 3.0, 0)), "right level only")


func test_shelter_follows_the_triangle() -> void:
	var y := _top()
	for turns in 4:
		var yaw := turns * 90.0
		svc._register(1, "tri_foundation", _at(0, y, 0, yaw), "")
		svc._register(2, "tri_roof", _at(0, y + 3.0, 0, yaw), "")
		var turn := Basis(Vector3.UP, deg_to_rad(yaw))
		for spot: Vector3 in [Vector3(-1, 0, -1), Vector3(-1.8, 0, 1.5), Vector3(1.5, 0, -1.8), Vector3(-0.1, 0, -0.1)]:
			assert_true(svc.is_enclosed(turn * spot + Vector3.UP * (y + 1.0)), "inside %s turn %d" % [spot, turns])
			assert_false(svc.is_enclosed(turn * -spot + Vector3.UP * (y + 1.0)), "outside %s turn %d" % [-spot, turns])
		svc._unregister(2)
		svc._register(2, "tri_roof", _at(0, y + 3.0, 0, yaw + 180.0), "")
		assert_false(svc.is_enclosed(turn * Vector3(-1, 0, -1) + Vector3.UP * (y + 1.0)), "ceiling over the wrong half")
		svc._unregister(2)
		svc._register(2, "roof", _at(0, y + 3.0, 0), "")
		assert_true(svc.is_enclosed(turn * Vector3(-1, 0, -1) + Vector3.UP * (y + 1.0)), "a square roof works too")
		svc._unregister(2)
		svc._unregister(1)
	assert_true(svc._cells.is_empty())


func test_snaps_are_stable_when_the_server_repeats_them() -> void:
	svc._register(1, "foundation", _at(0, _top(), 0), "")
	svc._register(2, "tri_foundation", _at(4, _top(), 0, 90.0), "")
	for piece: String in ["tri_foundation", "tri_floor", "tri_roof", "angled_wall", "angled_railing", "railing", "partition", "divider"]:
		for x: float in [-1.7, 0.0, 0.9, 2.0, 3.1, 5.8, 9.0]:
			for yaw: float in [0.0, 45.0, 90.0, 180.0, 265.0]:
				var a := svc.snap_transform(piece, _at(x, _top() + 0.9, 1.1, yaw))
				var b := svc.snap_transform(piece, a)
				assert_true(a.is_equal_approx(b), "%s x %.1f yaw %.0f" % [piece, x, yaw])


func test_facing_follows_the_tile_below_and_the_neighbours() -> void:
	svc._register(1, "tri_foundation", _at(0, _top(), 0, 90.0), "")
	var above := svc.suggest_yaw("tri_roof", Vector3(0, _top() + 3.0, 0), 0.0)
	assert_almost_eq(above, PI / 2.0, 0.001, "a ceiling faces like its foundation")
	svc._unregister(1)
	svc._register(2, "foundation", _at(4, _top(), 0), "")
	svc._register(3, "foundation", _at(0, _top(), 4), "")
	var yaw := svc.suggest_yaw("tri_foundation", Vector3(0, _top(), 0), 0.0)
	assert_eq(svc._tile_quarters("tri_foundation", _at(0, _top(), 0, rad_to_deg(yaw))), 0b0011, "short sides on both neighbours")
	assert_eq(svc.suggest_yaw("tri_foundation", Vector3(40, _top(), 0), 0.7), 0.7, "nothing near: as turned")
	assert_eq(svc.suggest_yaw("wall", Vector3(0, _top(), 0), 0.7), 0.7)


func test_painting_off_a_triangle_reaches_neighbours_and_the_other_half() -> void:
	for turns in 4:
		var tile := _at(4, 10, 4, turns * 90.0)
		for side: Vector3 in [Vector3.LEFT, Vector3.FORWARD]:
			assert_true(BuildPlacer.extend_half(tile * (side * 1.9), tile, 4.0).is_equal_approx(tile * (side * 4.0)))
		var long_side := tile * Vector3(-0.1, 0, -0.1)
		assert_eq(BuildPlacer.extend_half(long_side, tile, 4.0), long_side)


func test_meshes_are_shared_single_surface_and_face_outwards() -> void:
	for id: String in ["tri_foundation", "tri_floor", "tri_roof", "angled_wall", "railing", "angled_railing", "partition", "partition_door", "divider"]:
		var a := (_make(id).get_node("Hull") as MeshInstance3D).mesh
		var b := (_make(id).get_node("Hull") as MeshInstance3D).mesh
		assert_same(a, b, id)
		assert_eq(a.get_surface_count(), 1, id)
		assert_lt((a.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, 900, "%s stays light" % id)
	assert_ne((_make("wall").get_node("Hull") as MeshInstance3D).mesh, (_make("angled_wall").get_node("Hull") as MeshInstance3D).mesh)
	var arrays := (_make("tri_floor").get_node("Hull") as MeshInstance3D).mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, index.size(), 3):
		var face := (points[index[i + 1]] - points[index[i]]).cross(points[index[i + 2]] - points[index[i]])
		assert_lt(face.dot(normals[index[i]]), 0.0, "clockwise front")


func test_partition_doorway_is_wide_enough_to_walk_through() -> void:
	var piece := _make("partition_door")
	var player := AABB(Vector3(-0.45, 0.05, -0.45), Vector3(0.9, 1.9, 0.9))
	for node: Node in piece.find_children("*", "CollisionShape3D", false, false):
		var cs := node as CollisionShape3D
		var size := (cs.shape as BoxShape3D).size
		assert_false(AABB(cs.position - size / 2.0, size).intersects(player))


func test_triangular_foundation_grows_three_feet_on_a_slope() -> void:
	var piece := _make("tri_foundation")
	piece.position = Vector3(0, 10, 0)
	piece.fit_supports(func(_x: float, _z: float) -> float: return 7.0)
	var feet := piece.get_node("Feet") as MeshInstance3D
	assert_not_null(feet)
	for p: Vector3 in feet.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if p.y > -2.0 and p.x + p.z > 0.3:
			fail_test("a leg sticks out past the long side at %s" % p)
			return


func test_new_pieces_are_reachable_from_the_start() -> void:
	for id: String in ["tri_foundation", "tri_floor", "tri_roof", "angled_wall", "angled_door_wall", "angled_window_wall",
			"angled_railing", "railing", "partition", "partition_door", "divider"]:
		assert_true(Content.has_build_piece(id), id)
		assert_true(Content.get_blueprint("bp_survival_basics").unlocks_build_pieces.has(id), id)
	svc._register(1, "tri_roof", _at(0, 3, 0), "")
	svc._register(2, "angled_door_wall", _at(0, 0, 0, 45), "")
	assert_eq(svc.objective_count("roof"), 1)
	assert_eq(svc.objective_count("door_wall"), 1)
