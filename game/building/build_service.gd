class_name BuildService
extends WorldService
## Snap-grid base building: placement validation, spawning pieces (structures AND machines),
## deconstruction with refund, and the base's air/shelter zones.
## OWNER: agent D (building). STUB: implement the contract below.
##
## ENTITY CONTRACT for piece scenes (BuildPieceDef.scene_path), used by machines (agent E):
##   root node gets meta "entity_id" (int) and "piece_id" (String) before it enters the tree.
##   optional methods on the root:
##     on_placed(world: World, entity_id: int) -> void       # everyone, after entering the tree
##     serialize_entity() -> Dictionary                      # server, on save
##     deserialize_entity(data: Dictionary) -> void          # server, on load (after on_placed)
##     on_removed() -> void                                  # server, before freeing (clean up inventories)
## Pieces are replicated with a MultiplayerSpawner (world.make_entity_container) so late joiners
## get them automatically.

signal piece_placed(entity_id: int, piece_id: String)
signal piece_removed(entity_id: int)


func get_save_key() -> String:
	return "building"


## Server: {"pieces": [{"id": int, "piece": String, "xform": Array(12), "owner": String, "state": {}}]}
func serialize() -> Dictionary:
	return {}


func deserialize(_data: Dictionary) -> void:
	pass


## "" if `player_key` may place `piece_id` at `xform` (unlocked, affordable, no overlap...), else a reason.
func check_place(_player_key: String, _piece_id: String, _xform: Transform3D) -> String:
	return "not implemented"


## Client: ask the server to place a piece (pays cost from the caller's inventory).
func request_place(_piece_id: String, _xform: Transform3D) -> void:
	pass


## Client: ask the server to remove a piece and refund its cost.
func request_deconstruct(_entity_id: int) -> void:
	pass


## Server: place without cost checks (loading, tests, bots). Returns the new entity id (or 0).
func server_place(_piece_id: String, _xform: Transform3D, _owner_key: String = "", _state: Dictionary = {}) -> int:
	return 0


## Server: remove a piece; refund to `refund_to_key` if not "".
func server_remove(_entity_id: int, _refund_to_key: String = "") -> void:
	pass


func get_piece_node(_entity_id: int) -> Node3D:
	return null


## entity_id -> piece_id for all placed pieces.
func get_pieces() -> Dictionary:
	return {}


# --- Client-side placement mode (local player only) -----------------------------------------------

## Enter placement mode with a ghost preview for piece_id (the BuildPlacer handles input).
func begin_placement(_piece_id: String) -> void:
	pass


func cancel_placement() -> void:
	pass


func is_placing() -> bool:
	return false


## Snap a free transform to the build grid for a piece (shared by preview + server validation).
func snap_transform(_piece_id: String, xform: Transform3D) -> Transform3D:
	return xform
