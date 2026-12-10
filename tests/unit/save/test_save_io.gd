extends GutTest

var root := ""


func before_each() -> void:
	root = "user://test_saveio_%d" % Time.get_ticks_usec()


func after_each() -> void:
	NetTest._rm_rf(root)


func test_atomic_write_and_backups() -> void:
	var path := root.path_join("w/world.json")
	for i in 5:
		assert_eq(SaveIO.write_atomic(path, JSON.stringify({"n": i}), 3), OK)
	assert_eq(int(SaveIO.read_json(path, 3)["n"]), 4)
	assert_true(FileAccess.file_exists(path + ".bak1"))
	assert_true(FileAccess.file_exists(path + ".bak3"))
	assert_false(FileAccess.file_exists(path + ".bak4"), "only 3 backups kept")
	assert_eq(int(JSON.parse_string(FileAccess.get_file_as_string(path + ".bak1"))["n"]), 3)
	assert_false(FileAccess.file_exists(path + ".tmp"))


func test_corrupt_main_falls_back_to_backup() -> void:
	var path := root.path_join("w/world.json")
	SaveIO.write_atomic(path, JSON.stringify({"n": 1}), 2)
	SaveIO.write_atomic(path, JSON.stringify({"n": 2}), 2)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	assert_eq(int(SaveIO.read_json(path, 2)["n"]), 1)


func test_migration_from_v0() -> void:
	var migrated := SaveMigrations.migrate({"world": {}})
	assert_eq(int(migrated["schema_version"]), GameConstants.SAVE_SCHEMA_VERSION)
	assert_true(migrated.has("systems"))


func test_future_schema_rejected() -> void:
	var migrated := SaveMigrations.migrate({"schema_version": 999})
	assert_true(migrated.is_empty())
	assert_push_error("newer than this game")
