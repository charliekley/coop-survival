class_name SettingsPanel
extends VBoxContainer
## Settings shared by the main menu and the pause screen. Every control writes through
## `Settings.set_value(key, value)`.

const PRESETS: PackedStringArray = ["low", "medium", "high"]
const SLIDER_STEP := 0.01
const SENSITIVITY_RANGE := Vector2(0.1, 3.0)
const FOV_RANGE := Vector2(60.0, 110.0)
const VOLUME_KEYS: Dictionary = {"vol_master": "Master volume", "vol_music": "Music volume", "vol_sfx": "SFX volume", "vol_ambient": "Ambient volume"}
## In CrashGuard.Level order.
const SAFE_LABELS: PackedStringArray = ["Off", "Safe", "Compatibility"]
const LABEL_WIDTH := 200.0
const SWATCH_SIZE := 14

var _preset: OptionButton
var _render_scale: OptionButton
var _adaptive: CheckButton
var _safe: OptionButton
var _restart_note: Label
var _fullscreen: CheckButton
var _camera_motion: CheckButton
var _show_hints: CheckButton
var _invert_y: CheckButton
var _name_edit: LineEdit
var _suit_color: OptionButton
var _sliders: Dictionary = {}  # key -> HSlider


func _ready() -> void:
	if _preset != null:
		return
	add_theme_constant_override(&"separation", UiStyle.SPACING)
	_preset = OptionButton.new()
	for p: String in PRESETS:
		_preset.add_item(p.capitalize())
	_preset.item_selected.connect(_on_preset_selected)
	add_child(_row("Graphics preset", _preset))
	_render_scale = OptionButton.new()
	_render_scale.tooltip_text = "Resolution the 3D world is drawn at, upscaled with FSR. Lower it on laptops and integrated graphics. Menus stay sharp."
	_render_scale.add_item("Auto")
	for step: float in GraphicsPresets.RENDER_SCALE_STEPS:
		_render_scale.add_item(_percent(step))
	_render_scale.item_selected.connect(_on_render_scale_selected)
	add_child(_row("Render scale", _render_scale))
	_adaptive = CheckButton.new()
	_adaptive.tooltip_text = "Lowers the 3D resolution while the frame rate stays low, and restores it afterwards."
	_adaptive.toggled.connect(func(on: bool) -> void: Settings.set_value("adaptive_resolution", on))
	add_child(_row("Adaptive resolution", _adaptive))
	_safe = OptionButton.new()
	_safe.tooltip_text = "For PCs where the graphics driver resets. Safe draws the lightest version of the world. Compatibility also switches to OpenGL."
	for text: String in SAFE_LABELS:
		_safe.add_item(text)
	_safe.item_selected.connect(_on_safe_selected)
	add_child(_row("Safe graphics", _safe))
	_restart_note = UiStyle.label("Close and reopen Landfall to change renderer.", UiStyle.VARIATION_WARN)
	add_child(_restart_note)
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
	_show_hints = CheckButton.new()
	_show_hints.tooltip_text = "Pod system directives and the objective card on the HUD. Off hides them; the PDA still lists directives."
	_show_hints.toggled.connect(func(on: bool) -> void: Settings.set_value("show_hints", on))
	add_child(_row("Show hints", _show_hints))
	for key: String in VOLUME_KEYS:
		_add_slider(key, str(VOLUME_KEYS[key]), Vector2(0.0, 1.0))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Player name"
	_name_edit.max_length = 32
	_name_edit.custom_minimum_size.x = 260
	_name_edit.text_submitted.connect(func(t: String) -> void: Settings.set_value("player_name", t.strip_edges()))
	_name_edit.focus_exited.connect(func() -> void: Settings.set_value("player_name", _name_edit.text.strip_edges()))
	add_child(_row("Player name", _name_edit))
	_suit_color = OptionButton.new()
	_suit_color.tooltip_text = "The colour of your suit's bands, as other players see it."
	for id: String in SuitPalette.IDS:
		_suit_color.add_icon_item(_swatch(SuitPalette.color(id)), SuitPalette.display_name(id))
	_suit_color.item_selected.connect(func(i: int) -> void: Settings.set_value("suit_color", SuitPalette.IDS[i]))
	add_child(_row("Suit colour", _suit_color))
	reload()


func reload() -> void:
	if _preset == null:
		return
	var idx := PRESETS.find(str(Settings.get_value("graphics_preset", "medium")))
	_preset.select(maxi(idx, 0))
	_reload_render_scale()
	_adaptive.set_pressed_no_signal(bool(Settings.get_value("adaptive_resolution")))
	_safe.select(clampi(int(Settings.get_value("safe_graphics")), 0, SAFE_LABELS.size() - 1))
	_update_safe()
	_fullscreen.set_pressed_no_signal(bool(Settings.get_value("fullscreen", false)))
	_camera_motion.set_pressed_no_signal(bool(Settings.get_value("camera_motion", true)))
	_show_hints.set_pressed_no_signal(bool(Settings.get_value("show_hints", true)))
	_invert_y.set_pressed_no_signal(bool(Settings.get_value("invert_y", false)))
	for key: String in _sliders:
		(_sliders[key] as HSlider).set_value_no_signal(float(Settings.get_value(key, 1.0)))
	_name_edit.text = str(Settings.get_value("player_name", ""))
	_suit_color.select(maxi(SuitPalette.IDS.find(str(Settings.get_value("suit_color", SuitPalette.DEFAULT_ID))), 0))


func get_render_scale_option() -> OptionButton:
	return _render_scale


func _on_preset_selected(i: int) -> void:
	Settings.set_value("graphics_preset", PRESETS[i])
	_reload_render_scale()


func get_safe_option() -> OptionButton:
	return _safe


func _on_safe_selected(i: int) -> void:
	Settings.set_value("safe_graphics", i)
	_update_safe()


## The safe level replaces the preset, so the preset picker is greyed out while it is on.
func _update_safe() -> void:
	var level := _safe.selected
	_preset.disabled = level > CrashGuard.Level.OFF
	_restart_note.visible = DisplayServer.get_name() != "headless" \
		and CrashGuard.needs_restart(level, RenderingServer.get_current_rendering_method())


## Item 0 is Auto (the preset's own scale, shown in brackets); item i is RENDER_SCALE_STEPS[i - 1].
func _on_render_scale_selected(i: int) -> void:
	var value := GraphicsPresets.RENDER_SCALE_AUTO if i == 0 else GraphicsPresets.RENDER_SCALE_STEPS[i - 1]
	Settings.set_value("render_scale", value)


func _reload_render_scale() -> void:
	var preset := GraphicsPresets.load_preset(str(Settings.get_value("graphics_preset", GraphicsPresets.DEFAULT_PRESET)))
	_render_scale.set_item_text(0, "Auto (%s)" % _percent(GraphicsPresets.resolve_render_scale(preset, GraphicsPresets.RENDER_SCALE_AUTO)))
	var value := float(Settings.get_value("render_scale", GraphicsPresets.RENDER_SCALE_AUTO))
	var idx := 0
	if value > GraphicsPresets.RENDER_SCALE_AUTO:
		var best := INF
		for i: int in GraphicsPresets.RENDER_SCALE_STEPS.size():
			var d := absf(GraphicsPresets.RENDER_SCALE_STEPS[i] - value)
			if d < best:
				best = d
				idx = i + 1
	_render_scale.select(idx)


static func _percent(scale: float) -> String:
	return "%d %%" % roundi(scale * 100.0)


func get_suit_color_option() -> OptionButton:
	return _suit_color


static func _swatch(color: Color) -> ImageTexture:
	var img := Image.create(SWATCH_SIZE, SWATCH_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func get_invert_y_toggle() -> CheckButton:
	return _invert_y


func get_camera_motion_toggle() -> CheckButton:
	return _camera_motion


func get_show_hints_toggle() -> CheckButton:
	return _show_hints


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
