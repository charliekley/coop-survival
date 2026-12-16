class_name WorldSelectPanel
extends VBoxContainer
## World list for Solo / Host: load an existing save, delete (with confirm) or create a new world
## (name + optional seed). Emits `world_chosen(options)` with `{"world_name", "new", "seed"?}`.

signal world_chosen(options: Dictionary)

const SAVE_ROOT := "user://saves"
const DEFAULT_WORLD_NAME := "My World"
const LIST_MIN_HEIGHT := 220.0

## Difficulty id -> label (new worlds; stored in the world info).
const DIFFICULTIES: Dictionary = {"normal": "Normal", "relaxed": "Relaxed"}

## Show a port field (Direct IP hosting).
var show_port: bool = false
var save_root: String = SAVE_ROOT

var _list: VBoxContainer
var _name_edit: LineEdit
var _seed_edit: LineEdit
var _difficulty: OptionButton
var _port_edit: LineEdit
var _error: Label
var _recovery_dir := ""
var _confirm_dir: String = ""


func _ready() -> void:
	add_theme_constant_override(&"separation", UiStyle.SPACING)
	add_child(UiStyle.label("Saved worlds", UiStyle.VARIATION_HEADER))
	var scroll := UiScreen.make_scroll(LIST_MIN_HEIGHT)
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	add_child(HSeparator.new())
	add_child(UiStyle.label("New world", UiStyle.VARIATION_HEADER))
	var row := HBoxContainer.new()
	add_child(row)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "World name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_name_edit)
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "Seed (optional)"
	_seed_edit.custom_minimum_size.x = 180
	row.add_child(_seed_edit)
	_difficulty = OptionButton.new()
	for d: String in DIFFICULTIES:
		_difficulty.add_item(str(DIFFICULTIES[d]))
	_difficulty.tooltip_text = "Relaxed: oxygen, hunger and thirst drain at half speed and creatures hit half as hard."
	row.add_child(_difficulty)
	_port_edit = LineEdit.new()
	_port_edit.placeholder_text = "Port (default %d)" % Content.core_config.default_port
	_port_edit.custom_minimum_size.x = 160
	_port_edit.visible = show_port
	row.add_child(_port_edit)
	var create := UiStyle.button("Create", &"AccentButton")
	create.pressed.connect(_on_create)
	row.add_child(create)
	_error = UiStyle.label("", UiStyle.VARIATION_BAD)
	add_child(_error)
	refresh()


func selected_difficulty() -> String:
	return str(DIFFICULTIES.keys()[maxi(0, _difficulty.selected)]) if _difficulty != null else "normal"


func set_difficulty(id: String) -> void:
	_difficulty.select(maxi(0, DIFFICULTIES.keys().find(id)))


func set_show_port(on: bool) -> void:
	show_port = on
	if _port_edit != null:
		_port_edit.visible = on


func refresh() -> void:
	if _list == null:
		return
	UiStyle.clear_children(_list)
	_error.text = ""
	var worlds := SaveIO.list_worlds(save_root)
	if worlds.is_empty():
		_list.add_child(UiStyle.label("No saved worlds yet. Create one below.", UiStyle.VARIATION_DIM))
	for w: Dictionary in worlds:
		_list.add_child(_make_row(w))
		if _recovery_dir == str(w.dir):
			_show_backups(w)
	if _name_edit.text == "":
		_name_edit.text = _unique_name(DEFAULT_WORLD_NAME, worlds)


func _unique_name(base: String, worlds: Array[Dictionary]) -> String:
	var taken := PackedStringArray()
	for w: Dictionary in worlds:
		taken.append(str(w["dir"]))
	var candidate := base
	var n := 2
	while taken.has(SaveIO.sanitize_name(candidate)):
		candidate = "%s %d" % [base, n]
		n += 1
	return candidate


func _make_row(w: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var diff := str(w.get("difficulty", "normal"))
	var tag := "" if diff == "normal" else "  (%s)" % str(DIFFICULTIES.get(diff, diff))
	var name_label := UiStyle.label(str(w["world_name"]) + tag)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var saved := int(w["saved_unix"])
	row.add_child(UiStyle.label(Time.get_datetime_string_from_unix_time(saved, true) if saved > 0 else "", UiStyle.VARIATION_DIM))
	if _confirm_dir == str(w["dir"]):
		row.add_child(UiStyle.label("Delete?", UiStyle.VARIATION_WARN))
		var yes := UiStyle.button("Yes", &"DangerButton")
		yes.pressed.connect(func() -> void:
			SaveIO.delete_world(save_root, str(w["dir"]))
			_confirm_dir = ""
			refresh())
		row.add_child(yes)
		var no := UiStyle.button("No")
		no.pressed.connect(func() -> void:
			_confirm_dir = ""
			refresh())
		row.add_child(no)
	else:
		var load_btn := UiStyle.button("Load", &"AccentButton")
		load_btn.pressed.connect(func() -> void: _choose({"world_name": str(w["world_name"]), "new": false}))
		if not w.get("needs_recovery", false):
			row.add_child(load_btn)
		else:
			load_btn.free()
		var recover := UiStyle.button("Recover" if w.get("needs_recovery", false) else "Backups")
		recover.pressed.connect(func() -> void:
			_recovery_dir = "" if _recovery_dir == str(w.dir) else str(w.dir)
			refresh())
		row.add_child(recover)
		var del := UiStyle.button("Delete")
		del.pressed.connect(func() -> void:
			_confirm_dir = str(w["dir"])
			refresh())
		row.add_child(del)
	return row


func _on_create() -> void:
	var world_name := _name_edit.text.strip_edges()
	if world_name == "":
		_error.text = "Enter a world name."
		return
	for w: Dictionary in SaveIO.list_worlds(save_root):
		if str(w["dir"]) == SaveIO.sanitize_name(world_name):
			_error.text = "A world with that name already exists."
			return
	var opts := {"world_name": world_name, "new": true, "difficulty": selected_difficulty()}
	var seed_text := _seed_edit.text.strip_edges()
	if seed_text != "":
		opts["seed"] = int(seed_text) if seed_text.is_valid_int() else hash(seed_text)
	_choose(opts)


func _choose(opts: Dictionary) -> void:
	if show_port and _port_edit.text.strip_edges().is_valid_int():
		opts["port"] = int(_port_edit.text.strip_edges())
	Settings.set_value("last_world", str(opts["world_name"]))
	world_chosen.emit(opts)


func _show_backups(w: Dictionary) -> void:
	var path := save_root.path_join(str(w.dir)).path_join("world.json")
	var count := 0
	for i in range(1, Content.core_config.save_backups + 1):
		var source := "%s.bak%d" % [path, i]
		var data := SaveIO.read_json(source, 0, true)
		if data.is_empty() or int(data.get("schema_version", 0)) > GameConstants.SAVE_SCHEMA_VERSION:
			continue
		count += 1
		var stamp := Time.get_datetime_string_from_unix_time(int(data.get("saved_unix", 0)), true)
		var restore := UiStyle.button("Restore as new world   ·   Backup %d   ·   %s UTC" % [i, stamp])
		restore.pressed.connect(_restore_copy.bind(source, str(w.world_name)))
		_list.add_child(restore)
	if count == 0:
		_list.add_child(UiStyle.label("No readable backups for this version.", UiStyle.VARIATION_WARN))


func _restore_copy(source: String, original: String) -> void:
	var data := SaveIO.read_json(source, 0, true)
	if data.is_empty() or int(data.get("schema_version", 0)) > GameConstants.SAVE_SCHEMA_VERSION:
		_error.text = "This backup is unavailable."
		return
	var title := _unique_name(original + " Recovered", SaveIO.list_worlds(save_root))
	var path := SaveIO.world_dir(save_root, title).path_join("world.json")
	if SaveIO.has_save(path):
		_error.text = "That recovery name is in use."
		return
	data.world.info.world_name = title
	var result := SaveIO.write_atomic(path, JSON.stringify(data), 0)
	if result != OK:
		_error.text = "Recovery failed. " + error_string(result)
		return
	_recovery_dir = ""
	refresh()
	_error.text = "Restored as " + title
