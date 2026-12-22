extends GutTest
## Pins how much work the first expedition is (crash to first powered base), walked over real worlds by
## ExpeditionAudit. Before the Outfitter update the same walk took 29-30 nodes, 77-79 hits, 68-69 units and 16
## pieces of hull debris; if a cost, yield or placement change breaks a budget here, make the step more
## interesting instead of raising the number.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const WORLD_SEEDS: Array[int] = [1234, 7, 424242]
const MAX_NODES := 14
const MAX_HITS := 40
const MAX_UNITS := 50
const MAX_TRIPS := 4
const MAX_SAME_NODE := 7
## For a crew that finds no supply case at all.
const MAX_NODES_UNLUCKY := 19
const MAX_SAME_NODE_UNLUCKY := 9
## Directives before the signal: nothing here should need more than this many nodes.
const MAX_NODES_PER_DIRECTIVE := 3

var _envs: Dictionary = {}


func before_all() -> void:
	for world_seed: int in WORLD_SEEDS:
		var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
		add_child(env)
		env.build(world_seed)
		_envs[world_seed] = env


func after_all() -> void:
	for env: GameEnvironment in _envs.values():
		env.free()
	_envs.clear()


func _walk(world_seed: int, caches: bool) -> ExpeditionAudit:
	var audit := ExpeditionAudit.new()
	audit.walk(_envs[world_seed], world_seed, caches)
	return audit


func test_first_expedition_stays_within_budget() -> void:
	for world_seed: int in WORLD_SEEDS:
		var a := _walk(world_seed, true)
		var why := "seed %d\n%s" % [world_seed, a.report()]
		gut.p(why)
		assert_lte(a.total("nodes"), MAX_NODES, "nodes broken, " + why)
		assert_lte(a.total("hits"), MAX_HITS, "hits, " + why)
		assert_lte(a.total("units"), MAX_UNITS, "raw units, " + why)
		assert_lte(a.total("trips"), MAX_TRIPS, "returns to the pod, " + why)
		assert_lte(int(a.most_repeated()[1]), MAX_SAME_NODE, "same node again and again, " + why)
		assert_gte(a.total("caches", "survey_signal"), 1, "a supply case lies near the way to the signal, " + why)
		for row: Dictionary in a.steps:
			if str(row["id"]) != ExpeditionAudit.POWERED_BASE:
				assert_lte(int(row["nodes"]), MAX_NODES_PER_DIRECTIVE, "%s, %s" % [row["id"], why])


func test_missing_every_case_is_slower_but_not_a_grind() -> void:
	for world_seed: int in WORLD_SEEDS:
		var a := _walk(world_seed, false)
		var why := "seed %d\n%s" % [world_seed, a.report()]
		assert_eq(a.total("caches"), 0)
		assert_lte(a.total("nodes"), MAX_NODES_UNLUCKY, "nodes broken, " + why)
		assert_lte(int(a.most_repeated()[1]), MAX_SAME_NODE_UNLUCKY, why)
		assert_gt(a.total("nodes"), _walk(world_seed, true).total("nodes"), "finding cases is worth the detour, " + why)


func test_walk_is_deterministic() -> void:
	assert_eq(_walk(WORLD_SEEDS[0], true).report(), _walk(WORLD_SEEDS[0], true).report())


## Every world has each supply case once, on its own rule, near the place it belongs to.
func test_each_supply_case_is_placed_once() -> void:
	var cfg := load(GatherService.CONFIG_PATH) as GatherConfig
	for world_seed: int in WORLD_SEEDS:
		var env := _envs[world_seed] as GameEnvironment
		var found: Dictionary = {}
		for p: Dictionary in GatherService.plan_nodes(env, world_seed, cfg):
			if Content.get_resource_node(str(p["def"])).placement == CacheVisual.PLACEMENT:
				found[p["def"]] = int(found.get(p["def"], 0)) + 1
		assert_eq(found, {"cache_hull": 1, "cache_rigging": 1, "cache_survey": 1, "cache_galley": 1}, "seed %d" % world_seed)


## The damaged pod printer makes the first tools, and only a player-built fabricator makes parts.
func test_pod_printer_leads_to_a_built_fabricator() -> void:
	for id: String in ["scanner", "pickaxe", "build_tool"]:
		assert_eq(Content.get_recipe(id).station, "pod_fabricator", id)
	for id: String in ["metal_plate", "copper_wire", "o2_tank"]:
		assert_eq(Content.get_recipe(id).station, "fabricator", id)
	assert_eq(Content.get_build_piece("fabricator").requires_blueprint, "bp_fabricator")
	assert_gt(int(Content.get_build_piece("fabricator").cost.get("quartz", 0)), 0, "still needs the pickaxe")
