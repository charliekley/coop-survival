extends GutTest
## Tech-tree raw resources (docs/design/TECH_TREE.md): items, their nodes (drops, tool tiers) and where
## the nodes are placed (richer and rarer in more dangerous places).

const RAW: Array[String] = ["quartz", "spore_sac", "lumen_cap", "sulfur", "titanium_ore", "magmatite", "lithium_salt",
		"umbral_ore", "chitin_shard", "stalker_gland", "tender_relic"]
## node id -> [item it drops, required tool kind, required tier]
const NODES: Dictionary = {
	"quartz_outcrop": ["quartz", "pickaxe", 1], "spore_shroom": ["spore_sac", "", 0],
	"lumen_cap_patch": ["lumen_cap", "", 0], "sulfur_crust": ["sulfur", "pickaxe", 1],
	"titanium_seam": ["titanium_ore", "pickaxe", 2], "magmatite_vein": ["magmatite", "pickaxe", 2],
	"lithium_salt_crust": ["lithium_salt", "pickaxe", 1], "umbral_vein": ["umbral_ore", "pickaxe", 2],
	"tender_relic_node": ["tender_relic", "", 0],
}
const CAVE: Vector3 = Vector3(-150, 0, -130)

var _cfg: GatherConfig = load("res://data/config/gathering.tres")
var _pois: Dictionary = {
	"crash_site": Vector3.ZERO, "pod": Vector3(6, 0, 4), "grove": Vector3(-90, 0, 70),
	"ore_field": Vector3(100, 0, -80), "cave": CAVE, "artifact": Vector3(160, 0, 120),
}
var _vents: Array[Vector3] = [Vector3(200, 0, -150), Vector3(230, 0, 60)]
var _landmarks: Array[Vector3] = [Vector3(-200, 0, 200), Vector3(150, 0, 220)]


## Quadrants: badlands east, barrens south-west, grove north-west, meadow near the crash site.
static func _biome(x: float, z: float) -> String:
	if Vector2(x, z).length() < 60.0:
		return "meadow"
	if x > 0.0:
		return "badlands"
	return "barrens" if z < 0.0 else "grove"


## Rolling ground with steep ridges every 40 m (cliff walls for titanium seams).
static func _height(x: float, z: float) -> float:
	return absf(fposmod(x, 40.0) - 20.0) * 1.5 + z * 0.01


func _gen(seed_value: int) -> Array[Dictionary]:
	return NodePlacer.generate(seed_value, _pois, 640.0, _height, _cfg, _biome,
			{"vent_fields": _vents, "landmarks": _landmarks})


func test_raw_items_are_complete() -> void:
	for id: String in RAW:
		var def := Content.get_item(id)
		assert_not_null(def, "%s exists" % id)
		if def == null:
			continue
		assert_ne(def.description, "", "%s description" % id)
		assert_ne(def.usage, "", "%s usage" % id)
		assert_true(ResourceLoader.exists(def.icon_path), "%s icon" % id)
		assert_true(ResourceLoader.exists("res://assets/models/items/%s.glb" % id), "%s held model" % id)
		assert_gt(def.max_stack, 1, "%s stacks" % id)


func test_nodes_drop_their_resource_and_need_the_right_tool() -> void:
	var pickaxe := Content.get_item("pickaxe")
	var drill := Content.get_item("mining_drill")
	for id: String in NODES:
		var def := Content.get_resource_node(id)
		assert_not_null(def, "%s exists" % id)
		if def == null:
			continue
		var want: Array = NODES[id]
		assert_gt(int(def.drops.get(want[0], 0)), 0, "%s drops %s" % [id, want[0]])
		assert_eq(def.tool_kind, want[1], "%s tool" % id)
		assert_eq(def.required_tier, want[2], "%s tier" % id)
		if def.required_tier >= 2:
			assert_lt(pickaxe.tool_tier, def.required_tier, "%s is beyond the pickaxe" % id)
			assert_gte(drill.tool_tier, def.required_tier, "%s yields to the mining drill" % id)


func test_new_rules_keep_older_nodes_in_place() -> void:
	var old_cfg := _cfg.duplicate() as GatherConfig
	old_cfg.rules = _cfg.rules.slice(0, _cfg.shared_rng_rules)
	var before := NodePlacer.generate(5, _pois, 640.0, _height, old_cfg, _biome)
	var after := _gen(5)
	assert_gt(after.size(), before.size())
	for i in before.size():
		assert_eq(after[i]["pos"], before[i]["pos"], "node %d unchanged (save-stable ids)" % (i + 1))


func test_placement_follows_the_danger_ladder() -> void:
	var counts: Dictionary = {}
	for n: Dictionary in _gen(77):
		var id := str(n["def"])
		var p: Vector3 = n["pos"]
		counts[id] = int(counts.get(id, 0)) + 1
		match id:
			"titanium_seam":
				assert_eq(_biome(p.x, p.z), "badlands", "titanium only in the badlands")
				assert_lt(NodePlacer.normal_y(_height, p.x, p.z, _cfg.slope_probe), 0.81, "titanium on steep walls")
			"lithium_salt_crust":
				assert_eq(_biome(p.x, p.z), "barrens", "lithium only in the barrens")
			"umbral_vein":
				assert_lt(Vector2(p.x - CAVE.x, p.z - CAVE.z).length(), 4.6, "umbral only deep in the cave")
			"magmatite_vein":
				assert_lt(_nearest(p, _vents), 12.1, "magmatite only at vent fields")
			"tender_relic_node":
				assert_lt(_nearest(p, _landmarks), 3.1, "relics only at landmarks")
			"spore_shroom", "lumen_cap_patch":
				assert_true(_biome(p.x, p.z) == "grove" or Vector2(p.x + 90.0, p.z - 70.0).length() < 51.0, "%s in the grove" % id)
	for id: String in NODES:
		if id != "tender_relic_node":
			assert_gt(int(counts.get(id, 0)), 0, "placed some %s" % id)
	assert_lte(int(counts.get("tender_relic_node", 0)), 6, "relics are rare")
	assert_lt(int(counts.get("umbral_vein", 0)), int(counts.get("lithium_salt_crust", 0)), "umbral is rarer")


func test_quartz_richer_in_the_barrens() -> void:
	var barrens := 0
	var meadow := 0
	for n: Dictionary in _gen(9):
		if str(n["def"]) != "quartz_outcrop":
			continue
		var p: Vector3 = n["pos"]
		var b := _biome(p.x, p.z)
		if b == "barrens":
			barrens += 1
		elif b == "meadow":
			meadow += 1
	assert_gt(barrens, 0)
	assert_gt(meadow, 0, "a few quartz outcrops near the crash site")


static func _nearest(p: Vector3, sites: Array[Vector3]) -> float:
	var best := INF
	for s: Vector3 in sites:
		best = minf(best, Vector2(p.x - s.x, p.z - s.z).length())
	return best
