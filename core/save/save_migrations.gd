class_name SaveMigrations
extends RefCounted
## Upgrades old save dictionaries to GameConstants.SAVE_SCHEMA_VERSION.
##
## When you change the save format:
##   1. bump GameConstants.SAVE_SCHEMA_VERSION (say to N),
##   2. add `static func _migrate_to_N(data: Dictionary) -> Dictionary` below and a `match` arm,
##   3. add a test in tests/unit/save/test_save_migrations.gd with an old-format fixture.


static func migrate(data: Dictionary) -> Dictionary:
	var version := int(data.get("schema_version", 0))
	if version > GameConstants.SAVE_SCHEMA_VERSION:
		push_error("Save schema %d is newer than this game (%d). Update the game." % [version, GameConstants.SAVE_SCHEMA_VERSION])
		return {}
	while version < GameConstants.SAVE_SCHEMA_VERSION:
		version += 1
		match version:
			1: data = _migrate_to_1(data)
			_:
				push_error("Missing save migration to version %d" % version)
				return {}
		data["schema_version"] = version
	return data


## v0 -> v1: pre-release saves had no schema_version and no "systems" wrapper.
static func _migrate_to_1(data: Dictionary) -> Dictionary:
	if not data.has("systems"):
		data["systems"] = {}
	return data
