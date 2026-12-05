class_name SaveIO
extends RefCounted
## File-level save helpers: atomic writes (temp file + rename) and rotating backups.
## Layout: <save_root>/<world_name>/world.json, world.json.bak1 (newest) .. world.json.bakN.


static func world_dir(save_root: String, world_name: String) -> String:
	return save_root.path_join(sanitize_name(world_name))


static func sanitize_name(world_name: String) -> String:
	var out := ""
	for c: String in world_name.strip_edges():
		out += c if (c.is_valid_identifier() or c.is_valid_int() or c == "-") else "_"
	return out if out != "" else "world"


## Writes `text` to `path` atomically, rotating up to `backups` previous versions.
static func write_atomic(path: String, text: String, backups: int) -> Error:
	var dir := path.get_base_dir()
	var err := DirAccess.make_dir_recursive_absolute(dir)
	if err != OK:
		return err
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.flush()
	f.close()
	# Rotate backups: bakN-1 -> bakN, ..., current -> bak1.
	if FileAccess.file_exists(path) and backups > 0:
		for i in range(backups, 1, -1):
			var older := "%s.bak%d" % [path, i - 1]
			if FileAccess.file_exists(older):
				DirAccess.rename_absolute(older, "%s.bak%d" % [path, i])
		DirAccess.copy_absolute(path, path + ".bak1")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp, path)


## Reads and parses JSON. Falls back to the newest readable backup. Returns {} on failure.
static func read_json(path: String, backups: int) -> Dictionary:
	var candidates: Array[String] = [path]
	for i in range(1, backups + 1):
		candidates.append("%s.bak%d" % [path, i])
	for p: String in candidates:
		if not FileAccess.file_exists(p):
			continue
		var json := JSON.new()
		var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(p)) == OK else null
		if parsed is Dictionary:
			if p != path:
				push_warning("SaveIO: main save unreadable, recovered from %s" % p)
			return parsed
		push_warning("SaveIO: %s is corrupt" % p)
	return {}


## Lists saved worlds: [{"world_name", "dir", "saved_unix"}], newest first.
static func list_worlds(save_root: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(save_root)
	if d == null:
		return out
	for sub: String in d.get_directories():
		var path := save_root.path_join(sub).path_join("world.json")
		if not FileAccess.file_exists(path):
			continue
		var data := read_json(path, 0)
		var w: Dictionary = data.get("world", {})
		var info: Dictionary = w.get("info", {})
		out.append({"world_name": str(info.get("world_name", sub)), "dir": sub, "saved_unix": int(data.get("saved_unix", 0)),
			"difficulty": str(info.get("difficulty", "normal"))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["saved_unix"] > b["saved_unix"])
	return out


static func delete_world(save_root: String, dir_name: String) -> void:
	var dir := save_root.path_join(dir_name)
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f: String in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(dir)
