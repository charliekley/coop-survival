class_name CreatureService
extends WorldService
## Creature spawning (by time of day), server-side AI, damage and loot.
## OWNER: agent G (creatures). STUB: implement the contract below.
##
## Creatures are replicated with a spawner (world.make_entity_container) and a
## MultiplayerSynchronizer (server authority) for position/rotation/animation state.
## Attacks on players go through world.survival.server_damage(player_key, amount, "creature").

signal creature_died(entity_id: int, creature_id: String)


func get_save_key() -> String:
	return "creatures"


func serialize() -> Dictionary:
	return {}


func deserialize(_data: Dictionary) -> void:
	pass


## Client: melee hit on a creature with the held item.
func request_attack(_entity_id: int, _item_id: String) -> void:
	pass


## Server: damage a creature. source_key = attacking player ("" for environment).
func server_damage(_entity_id: int, _amount: float, _source_key: String = "") -> void:
	pass


## Server: spawn a creature (tests, debug). Returns entity id.
func server_spawn(_creature_id: String, _pos: Vector3) -> int:
	return 0


func get_creature_nodes() -> Array[Node3D]:
	return []
