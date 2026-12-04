class_name GatherService
extends WorldService
## Harvestable resource nodes (plants, rocks, ore, crash debris) with respawn.
## OWNER: agent B (inventory/gathering). STUB: implement the contract below.
##
## Design: on world configure the SERVER generates node placements from the seed and the
## environment POIs (stable ids 1..N for a given seed, so saves stay valid). Clients receive the node
## list in a snapshot on join (on_peer_ready) and instance the visuals locally (no spawner needed).
## Hitting a node: client calls request_hit(node_id, item_id) from the node's Interactable.used
## signal; server checks distance, tool kind/tier, counts hits, gives drops via
## world.inventory.server_give(), marks the node depleted and broadcasts node state.

signal node_state_changed(node_id: int, alive: bool)
## Owning client + server: a node broke and gave items.
signal harvested(player_key: String, node_id: int, drops: Dictionary)


func get_save_key() -> String:
	return "gathering"


## Server: {"depleted": {node_id: seconds_until_respawn}}
func serialize() -> Dictionary:
	return {}


func deserialize(_data: Dictionary) -> void:
	pass


## Client: hit a node with the held item ("" = bare hands).
func request_hit(_node_id: int, _item_id: String) -> void:
	pass


func is_node_alive(_node_id: int) -> bool:
	return true


func get_node_def(_node_id: int) -> ResourceNodeDef:
	return null


## Ids of all nodes (alive or not).
func get_node_ids() -> PackedInt32Array:
	return PackedInt32Array()


func get_node_position(_node_id: int) -> Vector3:
	return Vector3.ZERO
