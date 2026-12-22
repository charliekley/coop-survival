class_name SeedGenes
extends RefCounted
## Bred seeds. A seed's traits are part of its ITEM ID: "bulbstalk_seed~2010" is a bulbstalk seed with
## trait levels 2, 0, 1, 0 in the order of `Trait`. A wild seed is the plain id, never "~0000".
##
## Why the id: a slot is only {"id", "count"} everywhere (stacks, crates, links, pickups, saves, network
## snapshots), and equal ids are what stack. With the traits in the id every one of those paths keeps
## them without knowing they exist, two lines never merge, and old saves need no migration.
##
## `Content` only holds the ids in data/items, so ensure() derives and registers the ItemDef the first
## time a bred id shows up on a peer. Inventory and ItemPickup call it at the points where ids enter.
## There are at most crops x 256 of them and malformed ids are ignored, so a bad peer cannot flood it.

enum Trait { YIELD, GROWTH, THRIFT, HARDY }

const MARK := "~"
const TRAIT_COUNT := 4
const MAX_LEVEL := 3
const WILD := [0, 0, 0, 0]
const NAMES: PackedStringArray = ["Yield", "Growth", "Low thirst", "Hardiness"]
## Odds shown in the Genetics Lab and rolled by the host (roll() uses odds(), so they cannot differ).
## Parents that differ in a trait: chance of the better one.
const BETTER_PARENT := 0.65
## Parents that agree: chance to step up one level, from wild and from level 1-2.
const SPARK_WILD := 0.10
const SPARK := 0.25
## A plant sample teaches its trait one level at a time, up to this level. The last one takes a cross.
const SAMPLE_CAP := 2

static var _levels: Dictionary = {}
static var _registered: Dictionary = {}


static func is_bred(item_id: String) -> bool:
	return item_id.contains(MARK)


## The plain seed id of a bred id (any other id comes back unchanged).
static func base_id(item_id: String) -> String:
	var at := item_id.find(MARK)
	return item_id if at < 0 else item_id.left(at)


## Trait levels of an item id, indexed by Trait. All zero for wild seeds and anything malformed.
static func levels(item_id: String) -> Array:
	if not item_id.contains(MARK):
		return WILD
	if _levels.has(item_id):
		return _levels[item_id]
	var parsed := _parse(item_id)
	if parsed.is_empty():
		return WILD
	_levels[item_id] = parsed
	return parsed


static func level(item_id: String, which: int) -> int:
	return int(levels(item_id)[which])


## [] unless `item_id` is a well-formed bred id of a real crop.
static func _parse(item_id: String) -> Array:
	var at := item_id.find(MARK)
	var code := item_id.substr(at + 1)
	if at <= 0 or code.length() != TRAIT_COUNT or crop_of(item_id.left(at)) == null:
		return []
	var out: Array = []
	var sum := 0
	for i in TRAIT_COUNT:
		var n := code.unicode_at(i) - 48
		if n < 0 or n > MAX_LEVEL:
			return []
		out.append(n)
		sum += n
	return out if sum > 0 else []


static func crop_of(seed_item: String) -> CropDef:
	var cfg := load(FarmConfig.CONFIG_PATH) as FarmConfig
	return cfg.get_crop(seed_item) if cfg != null else null


## The item id for a crop with these levels.
static func make_id(seed_item: String, trait_levels: Array) -> String:
	var code := ""
	var sum := 0
	for i in TRAIT_COUNT:
		var n := clampi(int(trait_levels[i]), 0, MAX_LEVEL)
		code += str(n)
		sum += n
	return base_id(seed_item) + (MARK + code if sum > 0 else "")


# --- Breeding ---------------------------------------------------------------------------------------

## Possible outcomes for one trait: [[level, probability], ...], best first, adding up to 1.
static func odds(a: int, b: int) -> Array:
	if a != b:
		return [[maxi(a, b), BETTER_PARENT], [mini(a, b), 1.0 - BETTER_PARENT]]
	if a >= MAX_LEVEL:
		return [[a, 1.0]]
	var up := SPARK_WILD if a == 0 else SPARK
	return [[a + 1, up], [a, 1.0 - up]]


## Outcomes per trait for two seeds of the same crop.
static func cross_odds(a: String, b: String) -> Array:
	var la := levels(a)
	var lb := levels(b)
	var out: Array = []
	for i in TRAIT_COUNT:
		out.append(odds(la[i], lb[i]))
	return out


## Outcomes per trait for a seed and a plant sample teaching `taught`: only that trait can change.
static func sample_odds(a: String, taught: int) -> Array:
	var la := levels(a)
	var out: Array = []
	for i in TRAIT_COUNT:
		out.append([[la[i] + 1, BETTER_PARENT], [la[i], 1.0 - BETTER_PARENT]] if i == taught and la[i] < SAMPLE_CAP else [[la[i], 1.0]])
	return out


## One seedling's levels, drawn from `table` (cross_odds / sample_odds).
static func roll(table: Array, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for outcomes: Array in table:
		var pick := rng.randf()
		var got: int = outcomes[-1][0]
		for o: Array in outcomes:
			if pick < float(o[1]):
				got = o[0]
				break
			pick -= float(o[1])
		out.append(got)
	return out


# --- Item definitions ---------------------------------------------------------------------------------

## Makes `Content.get_item(item_id)` work for a bred seed. Cheap no-op for every other id.
static func ensure(item_id: String) -> void:
	DroneCharge.ensure(item_id)  # the other ids that carry a state enter at the same points
	if not item_id.contains(MARK):
		return
	var tree := Engine.get_main_loop() as SceneTree
	var content: Node = tree.root.get_node_or_null(^"Content") if tree != null else null
	if content == null:
		return
	var items: Dictionary = content.get("items")
	if items.has(item_id):
		return
	var base: ItemDef = items.get(base_id(item_id))
	var trait_levels := _parse(item_id)
	if base == null or trait_levels.is_empty():
		return
	var def := base.duplicate() as ItemDef
	def.id = item_id
	def.display_name = "%s +%d" % [base.display_name, rank(item_id)]
	def.description = "\n".join(describe(item_id))
	items[item_id] = def
	_registered[item_id] = true


## Sum of all trait levels: the "+N" in the name and on the icon.
static func rank(item_id: String) -> int:
	var sum := 0
	for n: int in levels(item_id):
		sum += n
	return sum


## One line per trait the seed has, in plain words.
static func describe(item_id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var l := levels(item_id)
	for i in TRAIT_COUNT:
		if l[i] > 0:
			out.append("%s %d: %s" % [NAMES[i], l[i], effect(item_id, i, l[i])])
	return out


## What `n` levels of a trait do for this seed's crop.
static func effect(item_id: String, which: int, n: int) -> String:
	var cfg := load(FarmConfig.CONFIG_PATH) as FarmConfig
	var crop := crop_of(item_id)
	if crop == null:
		return ""
	match which:
		Trait.YIELD:
			return "+%d per harvest" % cfg.bonus_harvest(crop, n)
		Trait.GROWTH:
			return "grows %d%% faster" % roundi(cfg.growth_per_level * n * 100.0)
		Trait.THRIFT:
			return "uses %d%% less water" % roundi(cfg.thrift_per_level * n * 100.0)
	return "keeps growing at %d%% speed when dark or dry" % roundi(cfg.hardy_per_level * n * 100.0)


## effect() in a word or two, for tables.
static func short_effect(item_id: String, which: int, n: int) -> String:
	var cfg := load(FarmConfig.CONFIG_PATH) as FarmConfig
	var crop := crop_of(item_id)
	if crop == null:
		return ""
	match which:
		Trait.YIELD:
			return "+%d crop" % cfg.bonus_harvest(crop, n)
		Trait.GROWTH:
			return "+%d%% speed" % roundi(cfg.growth_per_level * n * 100.0)
		Trait.THRIFT:
			return "-%d%% water" % roundi(cfg.thrift_per_level * n * 100.0)
	return "%d%% if dark, dry" % roundi(cfg.hardy_per_level * n * 100.0)


## Forgets derived definitions (tests, exit).
static func clear_cache() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var content: Node = tree.root.get_node_or_null(^"Content") if tree != null else null
	if content != null:
		for id: String in _registered:
			(content.get("items") as Dictionary).erase(id)
	_registered.clear()
	_levels.clear()
