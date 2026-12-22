class_name ExpeditionAudit
extends ProgressionSim
## Walks the first expedition over a real generated world and adds up the work: for every directive, then
## for a small sealed and powered room, a player who only fetches what the current step still lacks, always
## from the nearest node, and picks up any cache that lies near the way. Deterministic per seed. Unlike the
## reachability walk of ProgressionSim, everything is consumed.
##
## Counted per step: `units` taken from nodes, `nodes` broken, `hits`, `trips` (returns to the pod from
## the field), `metres` walked and `caches` opened.

const POWERED_BASE := "powered_base"
## Smallest room that holds air, with its machine and generator: what "first powered base" means here.
const BASE_PIECES := {"foundation": 1, "wall": 3, "door_wall": 1, "roof": 1, "oxygenator": 1, "biomass_generator": 1}
const CACHE_PLACEMENT := "cache"
## A cache's marker is noticed, and worth the detour, within this distance (m) of the way.
const CACHE_NOTICE := 30.0
## Farther than this from the pod counts as having been out.
const HOME_RADIUS := 15.0
const MAX_NODES := 400
const FIELDS: PackedStringArray = ["units", "nodes", "hits", "trips", "metres", "caches"]

## One Dictionary per step: {"id", FIELDS...}.
var steps: Array[Dictionary] = []
## resource node id -> how many were broken over the whole expedition (caches not included).
var harvests: Dictionary = {}

var _bag: Dictionary = {}
var _nodes: Array[Dictionary] = []
var _taken: Dictionary = {}
var _at: Vector3 = Vector3.ZERO
var _home: Vector3 = Vector3.ZERO
var _pois: Dictionary = {}
var _step_row: Dictionary = {}
var _sites: Dictionary = {}


## `use_caches` false = the walk without a single lucky find.
func walk(env: GameEnvironment, world_seed: int, use_caches: bool = true) -> void:
	for n: String in env.get_poi_names():
		_pois[n] = env.get_poi(n)
	_home = env.get_poi("pod")
	_at = _home
	for p: Dictionary in GatherService.plan_nodes(env, world_seed, _gather_cfg):
		var is_cache := Content.get_resource_node(str(p["def"])).placement == CACHE_PLACEMENT
		if use_caches or not is_cache:
			_nodes.append(p)
	for item_id: String in InventoryService.STARTING_ITEMS:
		_add(item_id, 1)
	_sites = {"hand": true, "pod_fabricator": true}
	for d: DirectiveDef in DirectiveChain.load_dir():
		_begin(d.id)
		match d.kind:
			DirectiveDef.KIND_OBTAIN:
				_gather_for(d.items)
			DirectiveDef.KIND_CRAFT:
				_make(Content.get_recipe(d.target))
			DirectiveDef.KIND_BUILD:
				_build_pieces({d.target: 1})
				_sites["fabricator"] = true
			DirectiveDef.KIND_BLUEPRINT, DirectiveDef.KIND_LOG:
				if _pois.has(d.poi):
					_walk_to(_pois[d.poi])
	_begin(POWERED_BASE)
	_build_pieces(BASE_PIECES)


func total(field: String, up_to: String = "") -> int:
	var sum := 0.0
	for row: Dictionary in steps:
		sum += float(row[field])
		if str(row["id"]) == up_to:
			break
	return roundi(sum)


## The kind of node broken most often, and how often.
func most_repeated() -> Array:
	var best := ["", 0]
	for id: String in harvests:
		if int(harvests[id]) > int(best[1]):
			best = [id, int(harvests[id])]
	return best


func report() -> String:
	var out := "%-20s" % "step"
	for f: String in FIELDS:
		out += "%8s" % f
	for row: Dictionary in steps:
		out += "\n%-20s" % row["id"]
		for f: String in FIELDS:
			out += "%8d" % roundi(float(row[f]))
	out += "\n%-20s" % "TOTAL"
	for f: String in FIELDS:
		out += "%8d" % total(f)
	return out + "\nharvests: %s" % harvests


# --- The walk ---------------------------------------------------------------------------------------------

func _begin(id: String) -> void:
	_step_row = {"id": id}
	for f: String in FIELDS:
		_step_row[f] = 0.0
	steps.append(_step_row)


func _count(field: String, amount: float) -> void:
	_step_row[field] = float(_step_row[field]) + amount


func _add(item_id: String, n: int) -> void:
	_bag[item_id] = int(_bag.get(item_id, 0)) + n


func _make(r: RecipeDef) -> void:
	_gather_for(r.inputs)
	_go_home()
	_spend(r.inputs)
	for k: Variant in r.outputs:
		_add(str(k), int(r.outputs[k]))


func _build_pieces(pieces: Dictionary) -> void:
	var cost: Dictionary = {}
	for id: String in pieces:
		var piece := Content.get_build_piece(id)
		for k: Variant in piece.cost:
			cost[k] = int(cost.get(k, 0)) + int(piece.cost[k]) * int(pieces[id])
	_gather_for(cost)
	_go_home()
	_spend(cost)


## Break the nearest useful node until `wanted` can be made from what is carried.
func _gather_for(wanted: Dictionary) -> void:
	for i in MAX_NODES:
		var lack := _shortfall(wanted)
		if lack.is_empty():
			return
		var best := -1
		var best_d := INF
		for n in _nodes.size():
			if _taken.has(n):
				continue
			var def := Content.get_resource_node(str(_nodes[n]["def"]))
			if def.placement == CACHE_PLACEMENT or not _has_tool(def) or not _drops_any(def, lack):
				continue
			var d := _flat(_at, _nodes[n]["pos"])
			if d < best_d:
				best_d = d
				best = n
		if best < 0:
			push_error("ExpeditionAudit: nothing drops %s" % [lack])
			return
		_walk_to(_nodes[best]["pos"])
		if not _taken.has(best) and not _shortfall(wanted).is_empty():
			_break_node(best)


func _break_node(n: int) -> void:
	_taken[n] = true
	var def := Content.get_resource_node(str(_nodes[n]["def"]))
	for k: Variant in def.drops:
		_add(str(k), int(def.drops[k]))
	if def.placement == CACHE_PLACEMENT:
		_count("caches", 1)
		return
	for k: Variant in def.drops:
		_count("units", int(def.drops[k]))
	_count("nodes", 1)
	_count("hits", def.hits_to_break)
	harvests[def.id] = int(harvests.get(def.id, 0)) + 1


func _go_home() -> void:
	if _flat(_at, _home) > HOME_RADIUS:
		_walk_to(_home)
		_count("trips", 1)


func _walk_to(to: Vector3) -> void:
	var from := _at
	for n in _nodes.size():
		if _taken.has(n):
			continue
		if Content.get_resource_node(str(_nodes[n]["def"])).placement != CACHE_PLACEMENT:
			continue
		var pos: Vector3 = _nodes[n]["pos"]
		var near := Geometry2D.get_closest_point_to_segment(Vector2(pos.x, pos.z), Vector2(from.x, from.z), Vector2(to.x, to.z))
		if near.distance_to(Vector2(pos.x, pos.z)) <= CACHE_NOTICE:
			_count("metres", _flat(_at, pos))
			_at = pos
			_break_node(n)
	_count("metres", _flat(_at, to))
	_at = to


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _has_tool(def: ResourceNodeDef) -> bool:
	if def.tool_kind == "":
		return true
	for id: String in _bag:
		var item := Content.get_item(id)
		if int(_bag[id]) > 0 and item.tool_kind == def.tool_kind and item.tool_tier >= def.required_tier:
			return true
	return false


func _drops_any(def: ResourceNodeDef, lack: Dictionary) -> bool:
	for k: Variant in def.drops:
		if lack.has(k):
			return true
	return false


# --- Materials --------------------------------------------------------------------------------------------

## Raw items still to gather before `wanted` can be made ({} = everything is in the bag).
func _shortfall(wanted: Dictionary) -> Dictionary:
	var bag := _bag.duplicate()
	var lack: Dictionary = {}
	for k: Variant in wanted:
		_take(str(k), int(wanted[k]), bag, lack)
	return lack


func _spend(wanted: Dictionary) -> void:
	var lack: Dictionary = {}
	for k: Variant in wanted:
		_take(str(k), int(wanted[k]), _bag, lack)
	if not lack.is_empty():
		push_error("ExpeditionAudit: spent more than was carried: %s" % [lack])


## Uses `n` of an item out of `bag`, crafting what is missing at a station the player already has.
func _take(item_id: String, n: int, bag: Dictionary, lack: Dictionary) -> void:
	var have := mini(n, int(bag.get(item_id, 0)))
	bag[item_id] = int(bag.get(item_id, 0)) - have
	n -= have
	if n <= 0:
		return
	var r := _recipe_for(item_id)
	if r == null:
		lack[item_id] = int(lack.get(item_id, 0)) + n
		return
	var per := int(r.outputs[item_id])
	var batches := ceili(float(n) / per)
	for k: Variant in r.inputs:
		_take(str(k), int(r.inputs[k]) * batches, bag, lack)
	bag[item_id] = int(bag.get(item_id, 0)) + batches * per - n


func _recipe_for(item_id: String) -> RecipeDef:
	for id: String in Content.recipes:
		var r := Content.get_recipe(id)
		if r.outputs.has(item_id) and (_sites.has(r.station) or r.station == "fabricator"):
			return r
	return null
