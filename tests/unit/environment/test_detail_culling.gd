extends GutTest
## Size-based draw distances for small decor (DetailCulling) and the Low preset's cheaper switches.


func _box(size: float, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3.ONE * size
	mi.mesh = b
	mi.position = pos
	return mi


func test_small_things_cull_closer_than_big_things() -> void:
	var low := GraphicsPresets.load_preset("low")
	var root := Node3D.new()
	add_child_autofree(root)
	var pebble := _box(0.2)
	var crate := _box(2.0, Vector3(10, 0, 0))
	var hull := _box(40.0)
	for n: Node3D in [pebble, crate, hull]:
		root.add_child(n)
	var furthest := DetailCulling.apply([root] as Array[Node], low)
	assert_eq(pebble.visibility_range_end, low.detail_range_min, "tiny props use the minimum range")
	assert_almost_eq(crate.visibility_range_end, DetailCulling.bounding_radius(crate) * low.detail_range_per_metre, 0.01)
	assert_gt(crate.visibility_range_end, pebble.visibility_range_end)
	assert_eq(hull.visibility_range_end, 0.0, "big hulls stay unlimited")
	assert_eq(furthest, 0.0, "something unlimited -> no overall limit")


func test_self_managed_ranges_are_left_alone_and_high_disables() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var managed := _box(0.5)
	managed.visibility_range_end = 77.0
	var prop := _box(0.5)
	root.add_child(managed)
	root.add_child(prop)
	var roots: Array[Node] = [root]
	assert_gt(DetailCulling.apply(roots, GraphicsPresets.load_preset("low")), 0.0, "all culled -> furthest range")
	assert_eq(managed.visibility_range_end, 77.0, "flora-style ranges untouched")
	assert_gt(prop.visibility_range_end, 0.0)
	DetailCulling.apply(roots, GraphicsPresets.load_preset("high"))
	assert_eq(prop.visibility_range_end, 0.0, "High draws everything")
	assert_eq(managed.visibility_range_end, 77.0)


func test_low_preset_culls_more_than_medium() -> void:
	var low := GraphicsPresets.load_preset("low")
	var med := GraphicsPresets.load_preset("medium")
	assert_lt(DetailCulling.range_for(1.0, low), DetailCulling.range_for(1.0, med))
	assert_false(low.node_shadows, "Low: resource nodes cast no shadows")
	assert_true(med.node_shadows)
