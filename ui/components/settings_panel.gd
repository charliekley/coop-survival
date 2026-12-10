class_name SettingsPanel
extends VBoxContainer
## Settings shared by the main menu and the pause screen. Every control writes through
## `Settings.set_value(key, value)`.

const PRESETS: PackedStringArray = ["low", "medium", "high"]
const SLIDER_STEP := 0.01
const SENSITIVITY_RANGE := Vector2(0.1, 3.0)
const FOV_RANGE := Vector2(60.0, 110.0)
const VOLUME_KEYS: Dictionary = {"vol_master": "Master volume", "vol_music": "Music volume", "vol_sfx": "SFX volume", "vol_ambient": "Ambient volume"}
const LABEL_WIDTH := 200.0

var _preset: OptionButton
var _fullscreen: CheckButton
var _camera_motion: CheckButton
var _invert_y: CheckButton
var _name_edit: LineEdit
var _sliders: Dictionary = {}  # key -> HSlider


func _ready() -> void:
	if _preset != null:
		return
	add_theme_constant_override(&"separation", UiStyle.SPACING)
	_preset = OptionButton.new()
	for p: String in PRESETS:
		_preset.add_item(p.capitalize())
	_preset.item_selected.connect(func(i: int) -> void: Settings.set_value("graphics_preset", PRESETS[i]))
	add_child(_row("Graphics preset", _preset))
	_fullscreen = CheckButton.new()
	_fullscreen.toggled.connect(func(on: bool) -> void: Settings.set_value("fullscreen", on))
	add_child(_row("Fullscreen", _fullscreen))
	_add_slider("mouse_sensitivity", "Mouse sensitivity", SENSITIVITY_RANGE)
	_invert_y = CheckButton.new()
	_invert_y.toggled.connect(func(on: bool) -> void: Settings.set_value("invert_y", on))
	add_child(_row("Invert mouse Y", _invert_y))
	_add_slider("fov", "Field of view", FOV_RANGE, 1.0)
	_camera_motion = CheckButton.new()
	_camera_motion.tooltip_text = "Head bob, sprint zoom and landing dip. Turn off if movement makes you queasy."
	_camera_motion.toggled.connect(func(on: bool) -> void: Settings.set_value("camera_motion", on))
	add_child(_row("Camera motion", _camera_motion))
	for key: String in VOLUME_KEYS:
		_add_slider(key, str(VOLUME_KEYS[key]), Vector2(0.0, 1.0))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Player name"
	_name_edit.max_length = 32
	_name_edit.custom_minimum_size.x = 260
	_name_edit.text_submitted.connect(func(t: String) -> void: Settings.set_value("player_name", t.strip_edges()))
	_name_edit.focus_exited.connect(func() -> void: Settings.set_value("player_name", _name_edit.text.strip_edges()))
	add_child(_row("Player name", _name_edit))
	reload()


func reload() -> void:
	if _preset == null:
		return
	var idx := PRESETS.find(str(Settings.get_value("graphics_preset", "medium")))
	_preset.select(maxi(idx, 0))
	_fullscreen.set_pressed_no_signal(bool(Settings.get_value("fullscreen", false)))
	_camera_motion.set_pressed_no_signal(bool(Settings.get_value("camera_motion", true)))
	_invert_y.set_pressed_no_signal(bool(Settings.get_value("invert_y", false)))
	for key: String in _sliders:
		(_sliders[key] as HSlider).set_value_no_signal(float(Settings.get_value(key, 1.0)))
	_name_edit.text = str(Settings.get_value("player_name", ""))


func get_invert_y_toggle() -> CheckButton:
	return _invert_y


func get_camera_motion_toggle() -> CheckButton:
	return _camera_motion


func get_slider(key: String) -> HSlider:
	return _sliders.get(key)


func _add_slider(key: String, label_text: String, value_range: Vector2, step: float = SLIDER_STEP) -> void:
	var s := HSlider.new()
	s.min_value = value_range.x
	s.max_value = value_range.y
	s.step = step
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v: float) -> void: Settings.set_value(key, v))
	_sliders[key] = s
	add_child(_row(label_text, s))


func _row(label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := UiStyle.label(label_text)
	l.custom_minimum_size.x = LABEL_WIDTH
	row.add_child(l)
	row.add_child(control)
	return row
