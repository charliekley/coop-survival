extends GutTest
## Procedural geometry sanity: outward normals, non-empty collision data, bounds.


func test_lathe_normals_point_outward() -> void:
	var prof := PackedVector2Array([Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(1.0, 2.0)])
	var cols := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var pm := ProcMeshes.lathe(prof, cols, 8)
	assert_gt(pm.faces().size(), 0)
	for i in pm.verts.size():
		var radial := Vector3(pm.verts[i].x, 0.0, pm.verts[i].z).normalized()
		assert_gt(pm.normals[i].dot(radial), 0.5, "normal %d faces outward" % i)


func test_triangle_winding_matches_normals() -> void:
	var prof := PackedVector2Array([Vector2(1.0, 0.0), Vector2(1.0, 1.0)])
	var pm := ProcMeshes.lathe(prof, PackedColorArray([Color.WHITE, Color.WHITE]), 8, Vector2(0.0, TAU), false)
	for t in range(0, pm.indices.size(), 3):
		var a := pm.verts[pm.indices[t]]
		var b := pm.verts[pm.indices[t + 1]]
		var c := pm.verts[pm.indices[t + 2]]
		var face_n := (c - a).cross(b - a).normalized()
		var centre := (a + b + c) / 3.0
		assert_gt(face_n.dot(Vector3(centre.x, 0.0, centre.z).normalized()), 0.0, "clockwise front faces outward")


func test_rock_is_deterministic() -> void:
	var a := ProcMeshes.rock(5, 1.0)
	var b := ProcMeshes.rock(5, 1.0)
	var c := ProcMeshes.rock(6, 1.0)
	assert_eq(a.verts, b.verts)
	assert_ne(a.verts, c.verts)
	assert_gt(a.get_aabb().size.y, 0.5)


func test_flora_meshes_not_empty() -> void:
	for pm: ProcMesh in [ProcMeshes.bulb_tree(1), ProcMeshes.grass_tuft(1, 1.0), ProcMeshes.mushroom(1), ProcMeshes.coral_fan(1.0), ProcMeshes.glow_stalk(1), ProcMeshes.standing_stone(3.0, 0.7, 1), ProcMeshes.panel(Vector2(2, 2), 0.1, 1)]:
		assert_false(pm.is_empty())
		assert_eq(pm.faces().size() % 3, 0)
