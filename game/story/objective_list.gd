class_name ObjectiveList
extends Resource
## Ordered guided objectives. Progress is derived, not stored: the current objective is the one after
## the furthest one already met, so it survives saves and can't get stuck if players skip ahead.

const DEFAULT_PATH := "res://data/config/objectives.tres"

@export var objectives: Array[ObjectiveDef] = []


static func load_default() -> ObjectiveList:
	var l := load(DEFAULT_PATH) as ObjectiveList
	return l if l != null else ObjectiveList.new()


## Index of the current objective for `player_key` (== objectives.size() when all are done).
## Works on any peer from replicated state (own inventory, unlocks, build registry, logs).
func current_index(world: World, player_key: String) -> int:
	for i in range(objectives.size() - 1, -1, -1):
		if is_met(world, player_key, objectives[i]):
			return i + 1
	return 0


static func is_met(world: World, player_key: String, o: ObjectiveDef) -> bool:
	if world == null or o == null:
		return false
	match o.kind:
		"item":
			if world.inventory == null:
				return false
			var n := 0
			for inv_id: String in [InventoryService.player_inv_id(player_key), InventoryService.equip_inv_id(player_key)]:
				var inv := world.inventory.get_inventory(inv_id)
				if inv != null:
					n += inv.count_of(o.target)
			return n >= o.count
		"blueprint":
			return world.unlocks != null and world.unlocks.is_blueprint_unlocked(player_key, o.target)
		"piece":
			return world.building != null and world.building.get_pieces_of(o.target).size() >= o.count
		"log":
			return world.story != null and world.story.has_log(player_key, o.target)
	return false
