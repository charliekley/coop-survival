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


func test_recover_missing_primary_into_an_independent_world() -> void:
	var path := root.path_join("Colony/world.json")
	var state := {"world":{"info":{"seed":123,"world_name":"Colony"}}, "systems":{}, "schema_version":2}
	assert_eq(SaveIO.write_atomic(path + ".bak1", JSON.stringify(state), 0), OK)
	assert_true(SaveIO.has_save(path))
	var worlds := SaveIO.list_worlds(root)
	assert_eq(worlds.size(), 1)
	assert_true(worlds[0].needs_recovery)
	var panel := WorldSelectPanel.new()
	panel.save_root = root
	add_child_autofree(panel)
	panel._show_backups(worlds[0])
	panel._restore_copy(path + ".bak1", "Colony")
	assert_false(FileAccess.file_exists(path))
	var copy := SaveIO.read_json(root.path_join("Colony_Recovered/world.json"), 0, true)
	assert_eq(copy.world.info.world_name, "Colony Recovered")
	assert_eq(int(copy.world.info.seed), 123)
	assert_eq(SaveIO.read_json(path + ".bak1", 0).world.info.world_name, "Colony")


func test_malformed_primary_does_not_replace_good_backup() -> void:
	var path := root.path_join("Outpost/world.json")
	var valid := JSON.stringify({"schema_version":2,"world":{"info":{"seed":42}}})
	SaveIO.write_atomic(path + ".bak1", valid, 0)
	SaveIO.write_atomic(path, "{}", 0)
	assert_eq(int(SaveIO.read_json(path, 1, true).world.info.seed), 42)
	assert_eq(SaveIO.write_atomic(path, valid, 1, true), OK)
	assert_eq(FileAccess.get_file_as_string(path + ".bak1"), valid)
