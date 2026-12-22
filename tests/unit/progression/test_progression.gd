extends GutTest
## Progression audit: simulates a fresh player over the content graph and reports dead ends.
## How to read a failure: docs/HANDOFF.md "Progression audit". Anything unreachable is listed with the
## missing link ("recipe X: input Y has no source"). Fix the DATA (add a source/recipe/unlock, fix an id);
## only intentionally unobtainable things go in the allowlists below, each with a reason.

const ENV_SCENE: String = "res://game/environment/environment.tscn"
const WORLD_SEEDS: Array[int] = [1234, 7, 424242]

## Intentionally unobtainable (id -> reason). Keep this short.
const UNOBTAINABLE: Dictionary = {
	"power_cell_empty": "only produced by draining a power_cell inside a charger (code), never crafted or dropped",
}
## Obtainable items that intentionally have no use yet (id -> reason).
const NO_USE_YET: Dictionary = {
	"power_cell": "goes into power_cell_charger slots (machine code, not a recipe or cost)",
	"power_cell_empty": "goes into power_cell_charger slots (machine code, not a recipe or cost)",
}
## Obtainable items with no use that need a DESIGN decision (id -> what is needed). Reported with pending()
## instead of failing; delete the entry when the use lands.
const PENDING_USE: Dictionary = {}

var _sim: ProgressionSim


func before_all() -> void:
	_sim = ProgressionSim.new()
	_sim.run()


func _report(title: String, lines: Array[String]) -> String:
	return "%s (%d):\n  %s" % [title, lines.size(), "\n  ".join(lines)]


func test_content_validates() -> void:
	var errs := Content.validate_all()
	assert_eq(errs.size(), 0, "content errors: %s" % [errs])


func test_every_item_reachable() -> void:
	var bad: Array[String] = []
	for id: String in Content.items:
		if _sim.items.has(id) or UNOBTAINABLE.has(id):
			continue
		var how: Array[String] = []
		for rid: String in Content.recipes:
			var r := Content.get_recipe(rid)
			if r.outputs.has(id):
				how.append("recipe %s: %s" % [rid, ", ".join(_sim.missing_for_recipe(r))])
		bad.append("item %s%s" % [id, " has no source at all (not a node/creature/bonus drop, crop, collector or recipe output)" if how.is_empty() else " <- " + " | ".join(how)])
	assert_eq(bad.size(), 0, _report("unreachable items", bad))


func test_every_recipe_craftable() -> void:
	var bad: Array[String] = []
	for rid: String in Content.recipes:
		if _sim.recipes_done.has(rid) or UNOBTAINABLE.has(rid):
			continue
		bad.append("recipe %s: %s" % [rid, ", ".join(_sim.missing_for_recipe(Content.get_recipe(rid)))])
	assert_eq(bad.size(), 0, _report("uncraftable recipes", bad))


func test_every_build_piece_buildable() -> void:
	var bad: Array[String] = []
	for pid: String in Content.build_pieces:
		if _sim.pieces_built.has(pid) or UNOBTAINABLE.has(pid):
			continue
		bad.append("piece %s: %s" % [pid, ", ".join(_sim.missing_for_piece(Content.get_build_piece(pid)))])
	assert_eq(bad.size(), 0, _report("unbuildable pieces/machines", bad))


func test_every_blueprint_unlockable() -> void:
	var bad: Array[String] = []
	for bid: String in Content.blueprints:
		if _sim.blueprints.has(bid) or UNOBTAINABLE.has(bid):
			continue
		bad.append("blueprint %s: %s" % [bid, ", ".join(_sim.missing_for_blueprint(bid))])
	assert_eq(bad.size(), 0, _report("blueprints that can never unlock", bad))


func test_every_resource_node_gatherable() -> void:
	var bad: Array[String] = []
	for nid: String in Content.resource_nodes:
		if _sim.nodes_gathered.has(nid) or UNOBTAINABLE.has(nid):
			continue
		bad.append("node %s: %s" % [nid, _sim.missing_for_node(Content.get_resource_node(nid))])
	assert_eq(bad.size(), 0, _report("resource nodes nobody can harvest", bad))


func test_blueprints_unlock_something_and_are_referenced() -> void:
	var bad: Array[String] = []
	for bid: String in Content.blueprints:
		var bp := Content.get_blueprint(bid)
		var gates := 0
		for rid: String in Content.recipes:
			if Content.get_recipe(rid).requires_blueprint == bid:
				gates += 1
		for pid: String in Content.build_pieces:
			if Content.get_build_piece(pid).requires_blueprint == bid:
				gates += 1
		if gates == 0 and bp.unlocks_recipes.is_empty() and bp.unlocks_build_pieces.is_empty():
			bad.append("blueprint %s gates nothing" % bid)
		# The lists on the blueprint and the requires_blueprint on the thing must agree.
		for rid: String in bp.unlocks_recipes:
			var rb := Content.get_recipe(rid).requires_blueprint if Content.has_recipe(rid) else bid
			if rb != bid:
				bad.append("blueprint %s lists recipe %s, which requires '%s'" % [bid, rid, rb])
		for pid: String in bp.unlocks_build_pieces:
			var pb := Content.get_build_piece(pid).requires_blueprint if Content.has_build_piece(pid) else bid
			if pb != bid:
				bad.append("blueprint %s lists piece %s, which requires '%s'" % [bid, pid, pb])
	assert_eq(bad.size(), 0, _report("blueprint wiring", bad))


func test_every_obtainable_item_has_a_use() -> void:
	var uses := _sim.item_uses()
	var bad: Array[String] = []
	for id: String in Content.items:
		if (uses[id] as Array).is_empty() and not NO_USE_YET.has(id) and not PENDING_USE.has(id):
			var src: String = str(_sim.source_of.get(id, "NO SOURCE"))
			bad.append("item %s (source: %s) has no use" % [id, src])
	assert_eq(bad.size(), 0, _report("items with no use (not a recipe input, build cost, fuel, seed, consumable, tool or gear)", bad))
	for id: String in PENDING_USE:
		if (uses[id] as Array).is_empty():
			pending("%s still has no use: %s" % [id, PENDING_USE[id]])


func test_every_raw_resource_is_consumed() -> void:
	var uses := _sim.item_uses()
	var bad: Array[String] = []
	for nid: String in Content.resource_nodes:
		for k: Variant in (Content.get_resource_node(nid).drops as Dictionary):
			if (uses[str(k)] as Array).is_empty() and not NO_USE_YET.has(str(k)) and not PENDING_USE.has(str(k)):
				bad.append("%s (dropped by node %s)" % [k, nid])
	assert_eq(bad.size(), 0, _report("raw resources nothing uses", bad))


func test_allowlists_have_no_stale_entries() -> void:
	for id: String in UNOBTAINABLE:
		var reachable: bool = _sim.items.has(id) or _sim.recipes_done.has(id) or _sim.pieces_built.has(id) \
				or _sim.blueprints.has(id) or _sim.nodes_gathered.has(id)
		assert_false(reachable, "%s is allowlisted as unobtainable but the walk reaches it: remove it" % id)
	var uses := _sim.item_uses()
	for id: String in NO_USE_YET:
		assert_true((uses.get(id, [1]) as Array).is_empty(), "%s is allowlisted as unused but has a use: remove it" % id)
	for id: String in PENDING_USE:
		assert_true(Content.has_item(id), "PENDING_USE lists unknown item %s" % id)


func test_creatures_spawn_in_real_biomes() -> void:
	for cid: String in Content.creatures:
		for b: Variant in (Content.get_creature(cid).spawn.get("biomes", []) as Array):
			assert_true(ProgressionSim.REACHABLE_BIOMES.has(str(b)), "creature %s spawns in unknown biome %s" % [cid, b])


# --- Against generated worlds -------------------------------------------------------------------------

func _make_env(world_seed: int) -> GameEnvironment:
	var env := (load(ENV_SCENE) as PackedScene).instantiate() as GameEnvironment
	add_child_autofree(env)
	env.build(world_seed)
	return env


## Node ids the walk gathers (or that something unlocks through) must really appear in each world.
func test_generated_worlds_place_every_needed_node() -> void:
	var cfg := load(GatherService.CONFIG_PATH) as GatherConfig
	for world_seed: int in WORLD_SEEDS:
		var env := _make_env(world_seed)
		var pois: Dictionary = {}
		for n: String in env.get_poi_names():
			pois[n] = env.get_poi(n)
		var sites: Array[Vector3] = []
		for id: String in env.get_landmarks():
			sites.append(env.get_poi(id))
		var groups := {"vent_fields": env.get_vent_fields(), "landmarks": sites}
		var placements := NodePlacer.generate(world_seed, pois, env.get_world_size(), env.get_height, cfg, env.get_biome_id, groups)
		var counts: Dictionary = {}
		for p: Dictionary in placements:
			counts[p["def"]] = int(counts.get(p["def"], 0)) + 1
		var missing: Array[String] = []
		for nid: String in Content.resource_nodes:
			if not counts.has(nid):
				missing.append(nid)
		assert_eq(missing.size(), 0, "seed %d: resource nodes never placed: %s" % [world_seed, missing])


## Every scannable the walk needs has enough instances in the world (fixed props, landmarks, node scans).
func test_generated_worlds_place_every_scan_source() -> void:
	var cfg := load(GatherService.CONFIG_PATH) as GatherConfig
	for world_seed: int in WORLD_SEEDS:
		var env := _make_env(world_seed)
		var names := env.get_poi_names()
		var have: Dictionary = {}
		for entry: Dictionary in ScanProps.LAYOUT:
			assert_true(names.has(str(entry["poi"])), "seed %d: poi %s for %s exists" % [world_seed, entry["poi"], entry["key"]])
			have[entry["id"]] = int(have.get(entry["id"], 0)) + 1
		assert_not_null(env.find_child(WreckInterior.NODE_NAME, true, false), "seed %d: wreck interior" % world_seed)
		for sid: String in WreckInterior.SCANS:
			have[sid] = 1
		for id: String in env.get_landmarks():
			have[ScanProps.LANDMARK_PREFIX + id] = 1
		var pois: Dictionary = {}
		for n: String in names:
			pois[n] = env.get_poi(n)
		var landmark_sites: Array[Vector3] = []
		for id: String in env.get_landmarks():
			landmark_sites.append(env.get_poi(id))
		# Same groups as GatherService (relic nodes lie at landmarks).
		var groups := {"vent_fields": env.get_vent_fields(), "landmarks": landmark_sites}
		for p: Dictionary in NodePlacer.generate(world_seed, pois, env.get_world_size(), env.get_height, cfg, env.get_biome_id, groups):
			var sid := Content.get_resource_node(str(p["def"])).scannable_id
			if sid != "":
				have[sid] = int(have.get(sid, 0)) + 1
		var bad: Array[String] = []
		for sid: String in Content.scannables:
			var s := Content.get_scannable(sid)
			if s.unlocks_blueprints.is_empty() and s.grants_log == "":
				continue
			if int(have.get(sid, 0)) < s.scans_required:
				bad.append("%s (%d placed, %d required)" % [sid, int(have.get(sid, 0)), s.scans_required])
		assert_eq(bad.size(), 0, "seed %d: scan sources missing: %s" % [world_seed, bad])


func test_each_bench_job_uses_known_items_and_has_a_solo_path() -> void:
	assert_true(_sim.pieces_built.has("mod_bench"))
	assert_true(_sim.pieces_built.has("solar_panel"))
	for key: String in ModBench.JOBS:
		var job: Array = ModBench.JOBS[key]
		for side: Dictionary in [job[1],job[2]]:
			assert_false(side.is_empty())
			for id: String in side:
				assert_true(Content.has_item(id),id)
				assert_true(_sim.items.has(id),id)
				assert_gt(int(side[id]),0)
