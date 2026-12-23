extends GutTest
## Badlands / barrens / relic content loop (docs/design/TECH_TREE.md "As built"): every raw resource has
## a recipe use, every recipe is reachable (its blueprint comes from a scannable, its inputs from nodes,
## creatures or other reachable recipes) and the heat gear sits where the plan puts it.

const RAW: Array[String] = ["quartz", "spore_sac", "lumen_cap", "sulfur", "titanium_ore", "magmatite", "lithium_salt",
		"umbral_ore", "chitin_shard", "stalker_gland", "tender_relic"]
## recipe id -> [station, blueprint]
const NEW_RECIPES: Dictionary = {
	"heat_shield_weave": ["fabricator", "bp_geothermal"],
	"tender_mantle": ["fabricator", "bp_tender_mantle"],
	"thermal_tonic": ["chem_lab", "bp_chemistry"],
	"oxygen_candle": ["chem_lab", "bp_chemistry"],
}
## Items a new player starts with or that are not crafted (tools handed out, pod stock).
const GIVEN: Array[String] = ["scanner", "build_tool"]


func _used_as_input(item_id: String) -> bool:
	for rid: String in Content.recipes:
		if (Content.recipes[rid] as RecipeDef).inputs.has(item_id):
			return true
	return false


func test_every_raw_resource_has_a_recipe_use() -> void:
	for id: String in RAW:
		assert_true(_used_as_input(id), "%s is used by some recipe" % id)
	for id: String in ["composite_plate", "umbral_alloy", "heat_core"]:
		assert_true(_used_as_input(id) or _used_by_piece(id), "%s has a sink" % id)


func _used_by_piece(item_id: String) -> bool:
	for pid: String in Content.build_pieces:
		if (Content.build_pieces[pid] as BuildPieceDef).cost.has(item_id):
			return true
	return false


func test_new_recipes_sit_at_the_planned_station_and_blueprint() -> void:
	for rid: String in NEW_RECIPES:
		var r := Content.get_recipe(rid)
		assert_not_null(r, rid)
		if r == null:
			continue
		var want: Array = NEW_RECIPES[rid]
		assert_eq(r.station, want[0], "%s station" % rid)
		assert_eq(r.requires_blueprint, want[1], "%s blueprint" % rid)
		assert_true(Content.get_blueprint(want[1]).unlocks_recipes.has(rid), "%s listed by its blueprint" % rid)
	var weave := Content.get_recipe("heat_shield_weave")
	for input: String in ["titanium_plate", "composite_plate", "heat_core"]:
		assert_true(weave.inputs.has(input), "weave uses %s (badlands materials)" % input)
	assert_true(Content.get_recipe("tender_mantle").inputs.has("tender_relic"))


func test_relic_is_not_needed_for_core_survival() -> void:
	for rid: String in Content.recipes:
		var r: RecipeDef = Content.recipes[rid]
		if r.inputs.has("tender_relic"):
			assert_eq(rid, "tender_mantle", "only the optional mantle takes a relic")
	for pid: String in Content.build_pieces:
		assert_false((Content.build_pieces[pid] as BuildPieceDef).cost.has("tender_relic"), "%s needs no relic" % pid)


## Fixed point: items obtainable from the world, then everything craftable from them with blueprints a
## scannable (or the default set) grants. Every recipe must end up craftable.
func test_every_recipe_is_reachable() -> void:
	var have: Dictionary = {}
	for id: String in GIVEN:
		have[id] = true
	for nid: String in Content.resource_nodes:
		var nd: ResourceNodeDef = Content.resource_nodes[nid]
		for k: Variant in nd.drops:
			have[str(k)] = true
		for k: Variant in nd.bonus_drops:
			have[str(k)] = true
	for cid: String in Content.creatures:
		for k: Variant in (Content.creatures[cid] as CreatureDef).drops:
			have[str(k)] = true
	var bps: Dictionary = {}
	for bid: String in Content.blueprints:
		if (Content.blueprints[bid] as BlueprintDef).default_unlocked:
			bps[bid] = true
	for sid: String in Content.scannables:
		for b: String in (Content.scannables[sid] as ScannableDef).unlocks_blueprints:
			bps[b] = true
	var craftable: Dictionary = {}
	var changed := true
	while changed:
		changed = false
		var can_study := true
		for pid: String in ["research_terminal","solar_panel"]:
			var piece := Content.get_build_piece(pid)
			if not bps.has(piece.requires_blueprint) or not have.has_all(piece.cost.keys()):
				can_study = false
		if can_study:
			for bid: String in ResearchTerminal.SAMPLES:
				if have.has(ResearchTerminal.SAMPLES[bid]):
					bps[bid] = true
		for rid: String in Content.recipes:
			if craftable.has(rid):
				continue
			var r: RecipeDef = Content.recipes[rid]
			if r.requires_blueprint != "" and not bps.has(r.requires_blueprint):
				continue
			var ok := true
			for k: Variant in r.inputs:
				if not have.has(str(k)):
					ok = false
					break
			if ok:
				craftable[rid] = true
				for k: Variant in r.outputs:
					have[str(k)] = true
				changed = true
		# The Atmospheric Processor fills empty canisters, once it can be built.
		var gas := Content.get_build_piece("atmospheric_processor")
		var air: Dictionary = Content.get_machine("atmospheric_processor").params
		if bps.has(gas.requires_blueprint) and have.has_all(gas.cost.keys()) and have.has(str(air["canister"])):
			for place: Array in (air["biomes"] as Dictionary).values() + [air["vent"]]:
				if not have.has(str(place[0])):
					have[str(place[0])] = true
					changed = true
		# A deployed Expedition Kit packs up spent.
		if have.has("expedition_kit") and not have.has("expedition_kit_spent"):
			have["expedition_kit_spent"] = true
			changed = true
	for rid: String in Content.recipes:
		assert_true(craftable.has(rid), "%s is reachable" % rid)
	assert_true(Content.get_scannable("tender_relic").unlocks_blueprints.has("bp_tender_mantle"))
