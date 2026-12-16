class_name SaveService
extends WorldService
## Server-only. Collects every persistent WorldService's serialize() into one versioned JSON file,
## autosaves on an interval, and restores state on load. File handling lives in SaveIO.
##
## Save file shape (schema 1):
## {
##   "schema_version": 1, "game_version": "0.1.0", "saved_unix": 1700000000,
##   "world": {"info": {...world info...}, "next_entity_id": 42},
##   "systems": {"<save_key>": {...service data...}, ...}
## }

signal saved(path: String)

var save_root: String = "user://saves"
var world_name: String = "world"
var last_save_error: Error = OK

var _autosave_timer: Timer


func setup(p_save_root: String, p_world_name: String) -> void:
	save_root = p_save_root
	world_name = p_world_name


func _ready() -> void:
	_autosave_timer = Timer.new()
	_autosave_timer.wait_time = maxf(10.0, Content.core_config.autosave_interval_s)
	_autosave_timer.timeout.connect(func() -> void:
		if is_server() and world.is_configured():
			save_now())
	add_child(_autosave_timer)
	world.configured.connect(func() -> void:
		if is_server():
			_autosave_timer.start(), CONNECT_ONE_SHOT)


func save_path() -> String:
	return SaveIO.world_dir(save_root, world_name).path_join("world.json")


func save_exists() -> bool:
	return SaveIO.has_save(save_path())


## Builds the full save dictionary (server only).
func build_save() -> Dictionary:
	var systems: Dictionary = {}
	for s: WorldService in world.get_services():
		var key := s.get_save_key()
		if key != "":
			systems[key] = s.serialize()
	return {
		"schema_version": GameConstants.SAVE_SCHEMA_VERSION,
		"game_version": GameConstants.game_version(),
		"saved_unix": int(Time.get_unix_time_from_system()),
		"world": {"info": world.info, "next_entity_id": world.get_next_entity_id()},
		"systems": systems,
	}


func save_now() -> Error:
	if not is_server():
		return ERR_UNAUTHORIZED
	var text := JSON.stringify(build_save(), "\t")
	last_save_error = SaveIO.write_atomic(save_path(), text, Content.core_config.save_backups, true)
	if last_save_error == OK:
		saved.emit(save_path())
	else:
		world.request_ui("message", {"text": "Save failed. " + error_string(last_save_error) + ". Check free space and retry."})
		push_error("SaveService: save failed: %s" % error_string(last_save_error))
	return last_save_error


## Reads + migrates. {} when missing/corrupt.
func read_save() -> Dictionary:
	var data := SaveIO.read_json(save_path(), Content.core_config.save_backups, true)
	if data.is_empty():
		return {}
	return SaveMigrations.migrate(data)


## Feeds each service its section. Called by World after configure().
func apply_loaded(data: Dictionary) -> void:
	var systems: Dictionary = data.get("systems", {})
	for s: WorldService in world.get_services():
		var key := s.get_save_key()
		if key != "" and systems.has(key):
			s.deserialize(systems[key])
