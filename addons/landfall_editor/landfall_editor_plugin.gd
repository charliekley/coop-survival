@tool
extends EditorPlugin
## On a PC that has never run GUT from the editor, writes the GUT panel's settings (test folders etc.)
## from res://.gutconfig.json so "Run All" works immediately. GUT keeps those settings per PC in
## user://, which is why they can't simply be committed. Never overwrites settings you changed.
## Listed BEFORE GUT in project.godot so it runs first.

const GUT_EDITOR_CONFIG := "user://gut_temp_directory/gut_editor_config.json"
const SOURCE_CONFIG := "res://.gutconfig.json"
## Keys copied from the command-line config; exit/junit settings stay GUT's editor defaults.
const COPIED_KEYS: PackedStringArray = ["dirs", "include_subdirs", "prefix", "suffix", "log_level",
	"hide_orphans", "double_strategy"]


func _enter_tree() -> void:
	if FileAccess.file_exists(GUT_EDITOR_CONFIG):
		return
	var src := FileAccess.get_file_as_string(SOURCE_CONFIG)
	var parsed: Variant = JSON.parse_string(src) if src != "" else null
	if not parsed is Dictionary:
		return
	var out: Dictionary = {}
	for k: String in COPIED_KEYS:
		if (parsed as Dictionary).has(k):
			out[k] = parsed[k]
	DirAccess.make_dir_recursive_absolute(GUT_EDITOR_CONFIG.get_base_dir())
	var f := FileAccess.open(GUT_EDITOR_CONFIG, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "\t"))
		print("Landfall: set up the GUT panel's test folders (tests/unit, tests/integration).")
