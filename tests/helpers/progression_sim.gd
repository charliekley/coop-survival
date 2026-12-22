class_name ProgressionSim
extends RefCounted
## Data-driven progression walk used by tests/unit/progression: a fresh player (starter kit + default
## unlocks) repeatedly gathers, crafts, builds and scans whatever the content allows until nothing new
## becomes reachable. Obtaining is monotonic (nothing is consumed), so the fixed point is the set of
## everything a player could ever get. Reads only `Content` plus the placement tables; no world needed.

## Biomes the walk may visit. All of them: hazards (heat, thin air, dark) are countered by gear, not locked.
const REACHABLE_BIOMES: Array[String] = ["meadow", "grove", "badlands", "barrens"]
const WORKBENCH_STATION := "hand"

var items: Dictionary = {}          # item id -> true (obtained at least once)
var blueprints: Dictionary = {}     # blueprint id -> true
var recipes_done: Dictionary = {}   # recipe id -> true (craftable at least once)
var pieces_built: Dictionary = {}   # build piece id -> true
var stations: Dictionary = {"hand": true}
var nodes_gathered: Dictionary = {} # resource node id -> true
var scanned: Dictionary = {}        # scannable id -> true (fully scanned)
var creatures_killed: Dictionary = {}
## item id -> first thing that provided it ("node:rock", "recipe:rope", ...), for reports.
var source_of: Dictionary = {}

## Resource node ids that world generation places (GatherConfig rules), and scan instance counts per
## scannable id. Filled by the constructor from the placement tables; tests may override.
var placed_nodes: Dictionary = {}
var scan_instances: Dictionary = {}
var starter_items: Array[String] = []

var _build_cfg: BuildConfig = BuildConfig.load_default()
var _farm_cfg: FarmConfig = load(FarmConfig.CONFIG_PATH) as FarmConfig
var _gather_cfg: GatherConfig = load(GatherService.CONFIG_PATH) as GatherConfig


func _init() -> void:
	for rule: NodeSpawnRule in _gather_cfg.rules:
		if rule.count > 0 and rule.chance > 0.0:
			placed_nodes[rule.node_id] = true
	for entry: Dictionary in ScanProps.LAYOUT:
		var sid := str(entry["id"])
		scan_instances[sid] = int(scan_instances.get(sid, 0)) + 1
	for sid: String in WreckInterior.SCANS:
		scan_instances[sid] = 1
	for sid: String in Content.scannables:
		if sid.begins_with(ScanProps.LANDMARK_PREFIX):
			scan_instances[sid] = 1
	for nid: String in Content.resource_nodes:
		var def := Content.get_resource_node(nid)
		if def.scannable_id != "" and placed_nodes.has(nid):
			scan_instances[def.scannable_id] = int(scan_instances.get(def.scannable_id, 0)) + 99
	for item_id: String in InventoryService.STARTING_ITEMS:
		starter_items.append(item_id)
	for f: Dictionary in _build_cfg.pod_fixtures:
		for item_id: Variant in (f.get("contents", {}) as Dictionary):
			starter_items.append(str(item_id))
		var piece := Content.get_build_piece(str(f.get("piece", "")))
		if piece != null:
			pieces_built[piece.id] = true


## Runs the walk to a fixed point. Returns the number of rounds.
func run() -> int:
	for item_id: String in starter_items:
		_obtain(item_id, "starter kit")
	for id: String in Content.blueprints:
		if (Content.blueprints[id] as BlueprintDef).default_unlocked:
			blueprints[id] = true
	for id: String in pieces_built:
		_add_station_of(id)
	var rounds := 0
	while _step():
		rounds += 1
	return rounds


func _obtain(item_id: String, source: String) -> bool:
	if items.has(item_id):
		return false
	items[item_id] = true
	source_of[item_id] = source
	return true


func _step() -> bool:
	var changed := false
	changed = _gather() or changed
	changed = _creatures() or changed
	changed = _craft() or changed
	changed = _build() or changed
	changed = _deploy() or changed
	changed = _farm() or changed
	changed = _scan() or changed
	if pieces_built.has("mod_bench") and pieces_built.has("solar_panel"):
		for job: String in ModBench.JOBS:
			var recipe: Array = ModBench.JOBS[job]
			if items.has_all(recipe[1].keys()):
				for id: String in recipe[2]:
					changed = _obtain(id,"mod_bench:"+job) or changed
	# Endings send up seeds from the ship (AftermathService). Only the seeds count here, so a parcel can
	# never hide that some other item lost its real source.
	if pieces_built.has("signal_array"):
		var after := AftermathConfig.load_default()
		for id: String in after.first_parcel.keys() + after.car_parcel.keys():
			if _farm_cfg.get_crop(id) != null:
				changed = _obtain(id, "aftermath") or changed
	# The keepsake in the hide by the lost pod (SideStories): found by following tracks, needs no tool.
	changed = _obtain(SideConfig.load_default().keepsake, "side_story") or changed
	if pieces_built.has("research_terminal") and pieces_built.has("solar_panel"):
		for bp: String in ResearchTerminal.SAMPLES:
			if not blueprints.has(bp) and items.has(ResearchTerminal.SAMPLES[bp]):
				blueprints[bp] = true
				changed = true
	return changed


## Carried kits become their piece without a builder tool; a used field shelter packs into a spent kit.
func _deploy() -> bool:
	var changed := false
	for item_id: String in items.keys():
		var def := Content.get_item(item_id)
		if def == null or def.deploys == "" or pieces_built.has(def.deploys):
			continue
		pieces_built[def.deploys] = true
		changed = true
		if def.deploys == FieldShelter.PIECE_ID:
			_obtain("expedition_kit_spent", "packed:" + def.deploys)
	return changed


# --- Capabilities -------------------------------------------------------------------------------------

func tool_tier(kind: String) -> int:
	var best := -1
	for item_id: String in items:
		var d := Content.get_item(item_id)
		if d != null and d.tool_kind == kind:
			best = maxi(best, d.tool_tier)
	return best


func can_gather(def: ResourceNodeDef) -> bool:
	if not placed_nodes.has(def.id):
		return false
	return def.tool_kind == "" or tool_tier(def.tool_kind) >= def.required_tier


func can_build_anything() -> bool:
	return not _build_cfg.require_build_tool or items.has(_build_cfg.build_tool_item)


func missing_for_node(def: ResourceNodeDef) -> String:
	if not placed_nodes.has(def.id):
		return "no placement rule in data/config/gathering.tres"
	return "needs a %s of tier %d (best owned: %d)" % [def.tool_kind, def.required_tier, tool_tier(def.tool_kind)]


func missing_for_recipe(r: RecipeDef) -> Array[String]:
	var out: Array[String] = []
	if r.requires_blueprint != "" and not blueprints.has(r.requires_blueprint):
		out.append("blueprint %s locked" % r.requires_blueprint)
	if not stations.has(r.station):
		out.append("no buildable station '%s'" % r.station)
	for k: Variant in r.inputs:
		if not items.has(str(k)):
			out.append("input %s has no source" % k)
	return out


func missing_for_piece(p: BuildPieceDef) -> Array[String]:
	var out: Array[String] = []
	if p.requires_blueprint != "" and not blueprints.has(p.requires_blueprint):
		out.append("blueprint %s locked" % p.requires_blueprint)
	if not can_build_anything():
		out.append("no %s" % _build_cfg.build_tool_item)
	for k: Variant in p.cost:
		if not items.has(str(k)):
			out.append("cost %s has no source" % k)
	return out


## Why nothing scans into this blueprint.
func missing_for_blueprint(bp_id: String) -> Array[String]:
	var out: Array[String] = []
	var found := false
	for sid: String in Content.scannables:
		var s := Content.get_scannable(sid)
		if not s.unlocks_blueprints.has(bp_id):
			continue
		found = true
		if int(scan_instances.get(sid, 0)) < s.scans_required:
			out.append("scannable %s needs %d placed instances, has %d" % [sid, s.scans_required, int(scan_instances.get(sid, 0))])
		else:
			out.append("scannable %s is placed but not scannable yet (no scanner?)" % sid)
	if not found:
		out.append("no scannable unlocks it and it is not default_unlocked")
	return out


# --- Steps --------------------------------------------------------------------------------------------

func _gather() -> bool:
	var changed := false
	for nid: String in Content.resource_nodes:
		var def := Content.get_resource_node(nid)
		if not can_gather(def):
			continue
		if not nodes_gathered.has(nid):
			nodes_gathered[nid] = true
			changed = true
		for k: Variant in def.drops:
			changed = _obtain(str(k), "node:" + nid) or changed
		for k: Variant in def.bonus_drops:
			changed = _obtain(str(k), "bonus:" + nid) or changed
	return changed


func _creatures() -> bool:
	var changed := false
	for cid: String in Content.creatures:
		var def := Content.get_creature(cid)
		var biomes: Array = def.spawn.get("biomes", [])
		var ok := biomes.is_empty()
		for b: Variant in biomes:
			ok = ok or REACHABLE_BIOMES.has(str(b))
		if not ok:
			continue
		creatures_killed[cid] = true
		for k: Variant in def.drops:
			changed = _obtain(str(k), "creature:" + cid) or changed
	return changed


func _craft() -> bool:
	var changed := false
	for rid: String in Content.recipes:
		var r := Content.get_recipe(rid)
		if not missing_for_recipe(r).is_empty():
			continue
		if not recipes_done.has(rid):
			recipes_done[rid] = true
			changed = true
		for k: Variant in r.outputs:
			changed = _obtain(str(k), "recipe:" + rid) or changed
	return changed


func _build() -> bool:
	var changed := false
	for pid: String in Content.build_pieces:
		var p := Content.get_build_piece(pid)
		if pieces_built.has(pid) or not p.buildable or not missing_for_piece(p).is_empty():
			continue
		pieces_built[pid] = true
		_add_station_of(pid)
		changed = true
	return changed


func _add_station_of(piece_id: String) -> void:
	var p := Content.get_build_piece(piece_id)
	var m := Content.get_machine(p.machine_id) if p != null and p.machine_id != "" else null
	if m == null:
		return
	if m.station != "":
		stations[m.station] = true
	var extra: Variant = m.params.get("stations", [])
	for s: Variant in extra:
		stations[str(s)] = true


## Growbeds turn seeds into crops; collectors bottle water.
func _farm() -> bool:
	var changed := false
	var has_bed := false
	for pid: String in pieces_built:
		var p := Content.get_build_piece(pid)
		var m := Content.get_machine(p.machine_id) if p != null and p.machine_id != "" else null
		if m == null:
			continue
		has_bed = has_bed or m.behaviour == "growbed"
		if m.behaviour == "collector":
			changed = _obtain(str(m.params.get("bottle_item", "")), "collector:" + pid) or changed
		# The Atmospheric Processor fills empty canisters with every gas its places offer.
		if m.behaviour == "atmospheric_processor" and items.has(str(m.params["canister"])):
			for place: Array in [m.params["vent"]] + (m.params["biomes"] as Dictionary).values():
				changed = _obtain(str(place[0]), "gas:" + pid) or changed
	if has_bed:
		for c: CropDef in _farm_cfg.crops:
			if items.has(c.seed_item):
				changed = _obtain(c.harvest_item, "crop:" + c.seed_item) or changed
	return changed


func _scan() -> bool:
	var changed := false
	if tool_tier("scanner") < 0:
		return false
	for sid: String in Content.scannables:
		var s := Content.get_scannable(sid)
		if scanned.has(sid) or int(scan_instances.get(sid, 0)) < s.scans_required:
			continue
		scanned[sid] = true
		changed = true
		for bp: String in s.unlocks_blueprints:
			if not blueprints.has(bp):
				blueprints[bp] = true
	return changed


# --- Uses ---------------------------------------------------------------------------------------------

## item id -> short list of what uses it ("recipe:x", "build:y", "fuel", "seed", ...). Empty = dead item.
func item_uses() -> Dictionary:
	var uses: Dictionary = {}
	for id: String in Content.items:
		uses[id] = []
	for job: String in ModBench.JOBS:
		for id: String in ModBench.JOBS[job][1]:
			_use(uses,id,"mod_bench:"+job)
	for rid: String in Content.recipes:
		for k: Variant in (Content.get_recipe(rid).inputs as Dictionary):
			_use(uses, str(k), "recipe:" + rid)
	for pid: String in Content.build_pieces:
		for k: Variant in (Content.get_build_piece(pid).cost as Dictionary):
			_use(uses, str(k), "build:" + pid)
	for mid: String in Content.machines:
		var m := Content.get_machine(mid)
		for k: Variant in (m.params.get("fuels", {}) as Dictionary):
			_use(uses, str(k), "fuel:" + mid)
		if m.params.has("canister"):
			_use(uses, str(m.params["canister"]), "gas:" + mid)
	for c: CropDef in _farm_cfg.crops:
		_use(uses, c.seed_item, "seed")
	for k: Variant in _farm_cfg.bed_water_items:
		_use(uses, str(k), "bed water")
	_use(uses, _farm_cfg.fertilizer_item, "fertilizer")
	for id: String in Content.items:
		var d := Content.get_item(id)
		if not d.consume_effects.is_empty():
			_use(uses, id, "consumable")
		if d.tool_kind != "":
			_use(uses, id, "tool:" + d.tool_kind)
		if d.equip_slot != "":
			_use(uses, id, "equip:" + d.equip_slot)
	return uses


func _use(uses: Dictionary, item_id: String, what: String) -> void:
	if uses.has(item_id):
		(uses[item_id] as Array).append(what)
