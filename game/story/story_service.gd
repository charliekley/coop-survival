class_name StoryService
extends WorldService
## Data logs: placement at POIs (from DataLogDef.spawn_poi/spawn_offset) and per-player collection.
## OWNER: agent C. STUB: implement the contract below.
##
## Log pickups are static and deterministic: every peer instances them locally on world configure
## for every DataLogDef with a spawn_poi. Interacting calls request_collect_log(log_id).

signal log_collected(player_key: String, log_id: String)


func get_save_key() -> String:
	return "story"


func serialize() -> Dictionary:
	return {}


func deserialize(_data: Dictionary) -> void:
	pass


func has_log(_player_key: String, _log_id: String) -> bool:
	return false


func get_collected_logs(_player_key: String) -> PackedStringArray:
	return PackedStringArray()


func request_collect_log(_log_id: String) -> void:
	pass


func server_grant_log(_player_key: String, _log_id: String) -> void:
	pass
