extends GutTest
## Held item models: Blender models (assets/models/items/<id>.glb) for every tool, within the triangle
## budget, with their glowing bits; the primitive stand-in for anything without one.

const TRIANGLE_BUDGET := 3000
const TOOLS: Array[String] = ["pickaxe", "mining_drill", "scanner", "build_tool", "survival_knife",
	"light_pick", "heavy_pick", "harvest_sickle", "wide_scanner", "long_scanner", "recon_drone"]
const GLOWING: Array[String] = ["pickaxe", "mining_drill", "scanner", "build_tool",
	"heat_shield_weave", "tender_mantle", "lens_mod", "lumen_spore"]


func _model(root: Node3D) -> Node3D:
	return root.get_node_or_null("Model") as Node3D


func _triangles(node: Node) -> int:
	var total := 0
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			total += (indices.size() if indices.size() > 0 else verts.size()) / 3
	return total


func _has_glow(node: Node) -> bool:
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if m != null and m.emission_enabled and m.emission.get_luminance() > 0.0:
				return true
	return false


func test_every_tool_item_has_a_blender_model() -> void:
	for id: String in Content.items:
		var def := Content.get_item(id)
		if def.category == ItemDef.Category.TOOL:
			assert_has(TOOLS, id, "%s is a tool with a model on the list" % id)
	for id: String in TOOLS:
		var def := Content.get_item(id)
		assert_not_null(def, id)
		assert_ne(HeldItemModels.model_path(def), "", "%s has a model file" % id)
		var root := HeldItemModels.build(def)
		assert_not_null(_model(root), "%s loads its Blender model" % id)
		root.free()


func test_every_item_has_a_blender_model() -> void:
	for id: String in Content.items:
		assert_ne(HeldItemModels.model_path(Content.get_item(id)), "",
			"%s has no model: add it to tools/blender/held_items*.py" % id)


func test_models_are_within_the_triangle_budget() -> void:
	var checked := 0
	for id: String in Content.items:
		var def := Content.get_item(id)
		if HeldItemModels.model_path(def) == "":
			continue
		var root := HeldItemModels.build(def)
		var model := _model(root)
		assert_not_null(model, "%s loads" % id)
		if model != null:
			var tris := _triangles(model)
			assert_between(tris, 1, TRIANGLE_BUDGET, "%s triangles" % id)
		root.free()
		checked += 1
	assert_gt(checked, TOOLS.size(), "items besides the tools have models too")


func test_glowing_parts_survive_import() -> void:
	for id: String in GLOWING:
		var root := HeldItemModels.build(Content.get_item(id))
		assert_true(_has_glow(root), "%s has an emissive part (screen, lens or tier strip)" % id)
		root.free()


func test_item_without_a_model_falls_back_to_primitives() -> void:
	var def := ItemDef.new()
	def.id = "no_such_item_model"
	def.tool_kind = "scanner"
	assert_eq(HeldItemModels.model_path(def), "")
	var root := HeldItemModels.build(def)
	assert_null(_model(root), "no Blender model")
	assert_gt(root.get_child_count(), 0, "primitive stand-in built")
	root.free()
	var none := HeldItemModels.build(null)
	assert_gt(none.get_child_count(), 0, "null def still gets a shape")
	none.free()


func test_primitive_stand_in_exists_for_every_item() -> void:
	for id: String in Content.items:
		var root := HeldItemModels.build_primitive(Content.get_item(id))
		assert_gt(root.get_child_count(), 0, "%s has a primitive stand-in" % id)
		root.free()
