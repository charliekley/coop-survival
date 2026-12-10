extends GutTest
## Resource node visuals: small plants cast no shadows and every node stops drawing at a per-placement
## distance that the graphics preset scales (collision and interaction are unaffected).

const CONFIG_PATH: String = "res://data/config/gathering.tres"
const NODE_DIR: String = "res://data/resource_nodes/"


func _node(id: String) -> ResourceNode:
	var cfg := load(CONFIG_PATH) as GatherConfig
	var vis := NodeVisuals.new()
	vis.set_config(cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var n := ResourceNode.new()
	n.setup(1, load(NODE_DIR + id + ".tres") as ResourceNodeDef, Vector3.ZERO, 0.0, 1.0, vis, rng, cfg, func(_a: int, _b: String) -> void: pass)
	add_child_autofree(n)
	return n


func _geometry(n: ResourceNode) -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	for g: Node in n.find_children("*", "GeometryInstance3D", true, false):
		out.append(g as GeometryInstance3D)
	return out


func test_small_plants_cast_no_shadows() -> void:
	var plant := _node("fiber_plant")
	var vein := _node("copper_vein")
	assert_gt(_geometry(plant).size(), 0)
	for g: GeometryInstance3D in _geometry(plant):
		assert_eq(g.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "plant: no shadow")
	for g: GeometryInstance3D in _geometry(vein):
		assert_eq(g.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "ore vein keeps its shadow")


func test_draw_distance_applies_to_all_visuals() -> void:
	var cfg := load(CONFIG_PATH) as GatherConfig
	var plant := _node("fiber_plant")
	var d := float(cfg.draw_distance["flora"]) * GraphicsPresets.load_preset("low").flora_visibility
	plant.set_draw_distance(d)
	for g: GeometryInstance3D in _geometry(plant):
		assert_almost_eq(g.visibility_range_end, d, 0.001)
	assert_lt(float(cfg.draw_distance["flora"]), float(cfg.draw_distance["ore"]), "plants fade before ore veins")
