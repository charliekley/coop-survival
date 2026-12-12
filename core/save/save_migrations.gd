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
			2: data = _migrate_to_2(data)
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


## v1 -> v2: worlds gained a terrain generator version (world info "terrain_version"). Worlds saved
## before it keep the gently rolling legacy terrain so their bases are not buried by new landforms.
static func _migrate_to_2(data: Dictionary) -> Dictionary:
	var world: Dictionary = data.get("world", {})
	var info: Dictionary = world.get("info", {})
	if not info.has("terrain_version"):
		info["terrain_version"] = GameEnvironment.LEGACY_TERRAIN_VERSION
	world["info"] = info
	data["world"] = world
	return data
