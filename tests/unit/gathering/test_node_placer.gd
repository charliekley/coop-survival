extends GutTest
## Deterministic node placement (pure function, no world).

var _cfg: GatherConfig = load("res://data/config/gathering.tres")
var _pois: Dictionary = {
	"crash_site": Vector3.ZERO, "pod": Vector3(6, 0, 4), "grove": Vector3(-90, 0, 70),
	"ore_field": Vector3(100, 0, -80), "cave": Vector3(-150, 0, -130), "artifact": Vector3(160, 0, 120),
}


func _gen(seed_value: int) -> Array[Dictionary]:
	return NodePlacer.generate(seed_value, _pois, 640.0, func(x: float, z: float) -> float: return x * 0.01 + z * 0.02, _cfg)


func test_same_seed_same_nodes() -> void:
	var a := _gen(42)
	var b := _gen(42)
	assert_eq(a.size(), b.size())
	for i in a.size():
		assert_eq(a[i]["def"], b[i]["def"])
		assert_eq(a[i]["pos"], b[i]["pos"])


func test_different_seed_differs() -> void:
	var a := _gen(1)
	var b := _gen(2)
	var same := 0
	for i in mini(a.size(), b.size()):
		if a[i]["pos"] == b[i]["pos"]:
			same += 1
	assert_lt(same, 3)


func test_counts_and_exclusion() -> void:
	var nodes := _gen(7)
	assert_gt(nodes.size(), 250)
	assert_lt(nodes.size(), 400)
	var pod: Vector3 = _pois["pod"]
	var counts: Dictionary = {}
	for n: Dictionary in nodes:
		var p: Vector3 = n["pos"]
		assert_gt(Vector2(p.x - pod.x, p.z - pod.z).length(), _cfg.pod_exclusion_radius, "clear of the pod")
		assert_true(Content.has_item("stone") and Content.get_resource_node(str(n["def"])) != null)
		counts[n["def"]] = int(counts.get(n["def"], 0)) + 1
	for def_id: String in ["crash_debris", "fiber_plant", "resin_pod", "water_bulb_plant", "loose_stones", "mender_frond", "rock", "copper_vein", "iron_vein", "glow_crystal_node"]:
		assert_gt(int(counts.get(def_id, 0)), 0, "has %s" % def_id)


func test_ore_clusters_at_ore_field() -> void:
	var nodes := _gen(11)
	var near := 0
	var iron := 0
	for n: Dictionary in nodes:
		if n["def"] == "iron_vein":
			iron += 1
			var p: Vector3 = n["pos"]
			if Vector2(p.x - 100.0, p.z + 80.0).length() <= 36.0:
				near += 1
	assert_gt(iron, 0)
	assert_eq(near, iron, "all iron at the ore field")


func test_biome_rules_place_only_in_their_biome() -> void:
	# Fake biomes: badlands east of x = 0, meadow west.
	var biome_fn := func(x: float, _z: float) -> String: return "badlands" if x > 0.0 else "meadow"
	# The original rule table (later rules have their own RNG; test_raw_resources covers them).
	var legacy := _cfg.duplicate() as GatherConfig
	legacy.rules = _cfg.rules.slice(0, _cfg.shared_rng_rules)
	var with_biomes := NodePlacer.generate(42, _pois, 640.0, func(_x: float, _z: float) -> float: return 0.0, legacy, biome_fn)
	var without := NodePlacer.generate(42, _pois, 640.0, func(_x: float, _z: float) -> float: return 0.0, legacy)
	assert_gt(with_biomes.size(), without.size(), "biome rules add nodes")
	for i in without.size():
		assert_eq(with_biomes[i]["pos"], without[i]["pos"], "older rules keep their nodes (save-stable ids)")
	var biome_rules := 0
	for rule: NodeSpawnRule in legacy.rules:
		if rule.biome == "badlands":
			biome_rules += rule.count
	var east := 0
	for i in range(without.size(), with_biomes.size()):
		var p: Vector3 = with_biomes[i]["pos"]
		if str(with_biomes[i]["def"]) in ["iron_vein", "copper_vein", "rock"]:
			assert_gt(p.x, 0.0, "badlands nodes are in the badlands")
			east += 1
	assert_gt(east, biome_rules / 2, "most badlands nodes found a spot")
