class_name PdaCatalog
extends RefCounted
## What the PDA shows a player: recipes they know (standard ones plus those their blueprints have
## unlocked) and the items they know about (anything in a known recipe or in their backpack).
## Locked recipes and unknown items stay hidden; the PDA only counts them ("3 still to discover").

const HAND_STATION := "hand"
const HAND_STATION_NAME := "By hand"
## Order and headings of the PDA sections, by ItemDef.Category.
const CATEGORY_ORDER: Array[int] = [
	ItemDef.Category.TOOL, ItemDef.Category.EQUIPMENT, ItemDef.Category.CONSUMABLE,
	ItemDef.Category.REFINED, ItemDef.Category.RESOURCE, ItemDef.Category.DEPLOYABLE, ItemDef.Category.STORY,
]
const CATEGORY_NAMES: Dictionary = {
	ItemDef.Category.TOOL: "Tools",
	ItemDef.Category.EQUIPMENT: "Equipment",
	ItemDef.Category.CONSUMABLE: "Food, water and medicine",
	ItemDef.Category.REFINED: "Materials",
	ItemDef.Category.RESOURCE: "Raw resources",
	ItemDef.Category.DEPLOYABLE: "Deployables",
	ItemDef.Category.STORY: "Artefacts",
}


static func category_name(category: int) -> String:
	return str(CATEGORY_NAMES.get(category, "Other"))


## A vehicle may carry a workbench, but it is never the place a recipe is named after.
const VEHICLE_BEHAVIOUR := "vehicle"


## "By hand", "Fabricator", "Field Cooker"... for a recipe station id.
static func station_name(station: String) -> String:
	if station == HAND_STATION or station == "":
		return HAND_STATION_NAME
	for m: MachineDef in Content.machines.values():
		if m.station == station and m.behaviour != VEHICLE_BEHAVIOUR:
			return m.display_name
	return station.capitalize()


## The first output of a recipe ("" when it has none).
static func output_id(r: RecipeDef) -> String:
	return "" if r.outputs.is_empty() else str(r.outputs.keys()[0])


## Category of a recipe = category of what it makes.
static func recipe_category(r: RecipeDef) -> int:
	var def := Content.get_item(output_id(r)) if Content.has_item(output_id(r)) else null
	return def.category if def != null else ItemDef.Category.REFINED


static func is_known(world: World, player_key: String, r: RecipeDef) -> bool:
	if r.requires_blueprint == "":
		return true
	return world != null and world.unlocks != null and world.unlocks.is_recipe_unlocked(player_key, r.id)


## Known recipes, optionally only one station's (station "" = all), sorted by name.
static func known_recipes(world: World, player_key: String, station: String = "") -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	for r: RecipeDef in Content.recipes.values():
		if (station == "" or CraftingService.supports(station, r.station)) and is_known(world, player_key, r):
			out.append(r)
	out.sort_custom(func(a: RecipeDef, b: RecipeDef) -> bool: return recipe_title(a) < recipe_title(b))
	return out


## How many recipes (of one station, or all) are still locked.
static func hidden_recipe_count(world: World, player_key: String, station: String = "") -> int:
	var n := 0
	for r: RecipeDef in Content.recipes.values():
		if (station == "" or CraftingService.supports(station, r.station)) and not is_known(world, player_key, r):
			n += 1
	return n


static func recipe_title(r: RecipeDef) -> String:
	return r.display_name if r.display_name != "" else Content.item_name(output_id(r))


## Item ids the player knows: inputs and outputs of known recipes, plus what they carry.
static func known_items(world: World, player_key: String) -> Array[String]:
	var seen: Dictionary = {}
	if world != null and world.unlocks.is_blueprint_unlocked(player_key,"bp_power"):
		for job: Array in ModBench.JOBS.values():
			for id: String in job[2]:
				seen[id] = true
	for r: RecipeDef in known_recipes(world, player_key):
		for k: Variant in r.inputs:
			seen[str(k)] = true
		for k: Variant in r.outputs:
			seen[str(k)] = true
	if world != null and world.inventory != null:
		for inv: Inventory in [world.inventory.get_local_inventory(), _local_equipment(world)]:
			if inv == null:
				continue
			for i in inv.size():
				var s := inv.get_slot(i)
				if not s.is_empty():
					seen[str(s["id"])] = true
	var out: Array[String] = []
	for id: Variant in seen:
		if Content.has_item(str(id)):
			out.append(str(id))
	out.sort_custom(func(a: String, b: String) -> bool: return Content.item_name(a) < Content.item_name(b))
	return out


## Groups item ids (or recipes, via `key_fn`) into [[category, [entries...]], ...] in CATEGORY_ORDER.
static func group_by_category(entries: Array, category_fn: Callable) -> Array:
	var buckets: Dictionary = {}
	for e: Variant in entries:
		var c: int = category_fn.call(e)
		if not buckets.has(c):
			buckets[c] = []
		(buckets[c] as Array).append(e)
	var out: Array = []
	for c: int in CATEGORY_ORDER:
		if buckets.has(c):
			out.append([c, buckets[c]])
	return out


static func item_category(item_id: String) -> int:
	var def := Content.get_item(item_id) if Content.has_item(item_id) else null
	return def.category if def != null else ItemDef.Category.RESOURCE


## Known recipes that make `item_id` / that use it as an ingredient.
static func recipes_making(world: World, player_key: String, item_id: String) -> Array[RecipeDef]:
	return known_recipes(world, player_key).filter(func(r: RecipeDef) -> bool: return r.outputs.has(item_id))


static func recipes_using(world: World, player_key: String, item_id: String) -> Array[RecipeDef]:
	return known_recipes(world, player_key).filter(func(r: RecipeDef) -> bool: return r.inputs.has(item_id))


static func _local_equipment(world: World) -> Inventory:
	return world.inventory.get_inventory(InventoryService.equip_inv_id(world.local_player_key()))
