extends GutTest
## Resource node models (tools/blender/nodes.py): every node has one, they stay game-sized and cheap,
## and NodeVisuals uses them (with the procedural look as the fallback).

const NODE_DIR: String = "res://data/resource_nodes/"
const CONFIG_PATH: String = "res://data/config/gathering.tres"
## Per-variant triangle budget (hundreds of nodes are on the map).
const MAX_TRIANGLES: int = 2500
## Authored at about 1 m; ResourceNode scales them 0.85..1.25.
const MAX_HEIGHT: float = 2.0
const MAX_FOOTPRINT: float = 1.6


func _defs() -> Array[ResourceNodeDef]:
	var out: Array[ResourceNodeDef] = []
	for f: String in DirAccess.get_files_at(NODE_DIR):
		if f.ends_with(".tres"):
			out.append(load(NODE_DIR + f) as ResourceNodeDef)
	return out


func test_every_node_has_a_game_sized_model() -> void:
	var cfg := load(CONFIG_PATH) as GatherConfig
	var defs := _defs()
	assert_gt(defs.size(), 9, "all resource nodes found")
	for def: ResourceNodeDef in defs:
		if def.placement == CacheVisual.PLACEMENT:
			continue   # built in code, see test_supply_caches.gd
		var meshes := FloraScatter.load_model_meshes(cfg.model_dir.path_join(def.id + ".glb"))
		assert_gt(meshes.size(), 1, "%s has a model with variants" % def.id)
		for m: Mesh in meshes:
			var tris := 0
			for s in m.get_surface_count():
				tris += (m.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			assert_lt(tris, MAX_TRIANGLES, "%s variant stays under the triangle budget" % def.id)
			var box := m.get_aabb()
			assert_between(box.end.y, 0.1, MAX_HEIGHT, "%s height" % def.id)
			assert_lt(maxf(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.z), absf(box.end.z))),
				MAX_FOOTPRINT, "%s footprint" % def.id)


func test_visuals_use_models_with_procedural_fallback() -> void:
	var cfg := load(CONFIG_PATH) as GatherConfig
	var vis := NodeVisuals.new()
	vis.set_config(cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var iron := load(NODE_DIR + "iron_vein.tres") as ResourceNodeDef
	var root := vis.build(iron, rng)
	var model := root.get_node_or_null("Model") as MeshInstance3D
	assert_not_null(model, "iron vein uses its Blender model")
	if model != null:
		assert_true(model.material_override is ShaderMaterial, "drawn with the flora shader")
	root.free()
	var missing := cfg.duplicate() as GatherConfig
	missing.model_dir = "res://no_such_dir/"
	var fallback := NodeVisuals.new()
	fallback.set_config(missing)
	var proc := fallback.build(iron, rng)
	assert_null(proc.get_node_or_null("Model"), "no model -> procedural parts")
	assert_gt(proc.get_child_count(), 1, "procedural ore has parts")
	proc.free()
	vis.set_night_glow(0.7)
	var again := vis.build(iron, rng)
	var mat := (again.get_node("Model") as MeshInstance3D).material_override as ShaderMaterial
	assert_almost_eq(float(mat.get_shader_parameter("glow")), 0.7, 0.001, "models follow the night glow")
	again.free()


func test_nodes_are_pushed_out_of_landmarks() -> void:
	var placements: Array[Dictionary] = [
		{"pos": Vector3(10, 0, 0)}, {"pos": Vector3(3, 0, 4)}, {"pos": Vector3(100, 0, 0)}, {"pos": Vector3(0, 0, 0)},
	]
	var zones: Array[Vector3] = [Vector3(0, 0, 8)]
	NodePlacer.push_out_of(placements, zones, func(_x: float, _z: float) -> float: return 2.0)
	assert_eq(placements[0]["pos"], Vector3(10, 0, 0), "outside: untouched")
	assert_almost_eq((placements[1]["pos"] as Vector3).distance_to(Vector3(4.8, 2.0, 6.4)), 0.0, 0.001, "moved to the edge, away from the centre")
	assert_eq(placements[2]["pos"], Vector3(100, 0, 0))
	assert_eq(placements[3]["pos"], Vector3(8, 2, 0), "dead centre goes along +X")
	assert_eq(placements.size(), 4, "ids (list order) unchanged")


func test_mineral_finishes_share_grain_and_reuse_materials() -> void:
	var visuals := NodeVisuals.new()
	visuals.set_config(load(CONFIG_PATH))
	var colors := {}
	for id: String in NodeVisuals.MINERALS:
		var mat := visuals._model_material(id)
		assert_same(mat, visuals._model_material(id))
		assert_same(mat.get_shader_parameter("grain_map"), PropModel._noise_texture())
		colors[mat.get_shader_parameter("seam_color")] = true
	assert_eq(colors.size(), 9)


func test_stones_swap_to_a_simple_far_mesh() -> void:
	var cfg := load(CONFIG_PATH) as GatherConfig
	var with_far := 0
	for def: ResourceNodeDef in _defs():
		var path := cfg.model_dir.path_join(def.id + ".glb")
		var near := FloraScatter.load_model_meshes(path)
		var far := FloraScatter.load_model_meshes(path, FloraScatter.FAR_PREFIX)
		if far.is_empty():
			continue
		with_far += 1
		assert_eq(far.size(), near.size(), "%s: a far mesh per variant" % def.id)
	assert_gt(with_far, 8, "the ores have far meshes")
	var vis := NodeVisuals.new()
	vis.set_config(cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n := ResourceNode.new()
	n.setup(1, load(NODE_DIR + "iron_vein.tres") as ResourceNodeDef, Vector3.ZERO, 0.0, 1.0, vis, rng, cfg, func(_a: int, _b: String) -> void: pass)
	add_child_autofree(n)
	var model := n.find_child("Model", true, false) as MeshInstance3D
	var far_model := n.find_child(NodeVisuals.FAR_MODEL, true, false) as MeshInstance3D
	assert_false(far_model.visible, "only the full model until a draw distance is set")
	n.set_draw_distance(100.0, 20.0)
	assert_true(far_model.visible)
	assert_almost_eq(model.visibility_range_end, 20.0, 0.001)
	assert_almost_eq(far_model.visibility_range_begin, 20.0, 0.001, "takes over where the full model stops")
	assert_almost_eq(far_model.visibility_range_end, 100.0, 0.001)
	n.set_draw_distance(100.0)
	assert_false(far_model.visible)
	assert_almost_eq(model.visibility_range_end, 100.0, 0.001)
