class_name PauseScreen
extends UiScreen
## Pause menu (Esc). The game keeps running (multiplayer). Resume, settings, controls, invite friends,
## join info with Copy, save now (host), quit to menu, quit game.

const SETTINGS_MIN_WIDTH := 560.0
const CONTROLS_HEIGHT := 440.0

var _main_box: VBoxContainer
var _settings: SettingsPanel
var _controls: ScrollContainer
var _more: Label
var _settings_scroll: ScrollContainer
var _invite: Button
var _join_row: HBoxContainer
var _join_label: Label
var _save: Button


func _init() -> void:
	screen_id = "pause"
	title = "Paused"
	super._init()
	_panel.custom_minimum_size = Vector2(620, 480)


func _build_body(body: VBoxContainer) -> void:
	_main_box = VBoxContainer.new()
	body.add_child(_main_box)
	var resume := UiStyle.button("Resume", &"AccentButton")
	resume.pressed.connect(func() -> void: close_requested.emit())
	_main_box.add_child(resume)
	var settings_btn := UiStyle.button("Settings")
	settings_btn.pressed.connect(func() -> void: _show_settings(true))
	_main_box.add_child(settings_btn)
	var controls_btn := UiStyle.button("Controls")
	controls_btn.name = "ControlsButton"
	controls_btn.pressed.connect(func() -> void: show_page("controls"))
	_main_box.add_child(controls_btn)
	_invite = UiStyle.button("Invite friends")
	_invite.pressed.connect(_on_invite)
	_main_box.add_child(_invite)
	_join_row = HBoxContainer.new()
	_main_box.add_child(_join_row)
	_join_label = UiStyle.label("", UiStyle.VARIATION_DIM)
	_join_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_row.add_child(_join_label)
	var copy := UiStyle.button("Copy")
	copy.pressed.connect(_on_copy)
	_join_row.add_child(copy)
	_save = UiStyle.button("Save now")
	_save.pressed.connect(_on_save)
	_main_box.add_child(_save)
	_main_box.add_child(HSeparator.new())
	var menu := UiStyle.button("Quit to menu")
	menu.pressed.connect(_quit_to_menu)
	_main_box.add_child(menu)
	var quit := UiStyle.button("Quit game", &"DangerButton")
	quit.pressed.connect(_on_quit_game)
	_main_box.add_child(quit)
	_settings = SettingsPanel.new()
	_settings.custom_minimum_size.x = SETTINGS_MIN_WIDTH
	_settings.visible = false
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var settings_scroll := make_scroll(CONTROLS_HEIGHT)
	settings_scroll.visible = false
	settings_scroll.add_child(_settings)
	body.add_child(settings_scroll)
	_settings_scroll = settings_scroll
	_controls = make_scroll(CONTROLS_HEIGHT)
	_controls.name = "Controls"
	_controls.visible = false
	_controls.add_child(ControlsList.new())
	body.add_child(_controls)
	_more = UiStyle.label("Scroll for more", UiStyle.VARIATION_DIM)
	_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more.hide()
	body.add_child(_more)
	for scroll: ScrollContainer in [_controls, settings_scroll]:
		scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _refresh_more())
		scroll.get_v_scroll_bar().changed.connect(_refresh_more)
	var back := UiStyle.button("Back")
	back.name = "BackButton"
	back.visible = false
	back.pressed.connect(func() -> void: show_page("main"))
	body.add_child(back)


## Says so while the open page has more below the fold.
func _refresh_more() -> void:
	var scroll := _settings_scroll if _settings.visible else _controls
	var bar := scroll.get_v_scroll_bar()
	_more.visible = scroll.visible and bar.value + bar.page < bar.max_value - 1.0


func _show_settings(on: bool) -> void:
	show_page("settings" if on else "main")


## "main", "settings" or "controls".
func show_page(page: String) -> void:
	_main_box.visible = page == "main"
	_settings.visible = page == "settings"
	_settings_scroll.visible = _settings.visible
	_controls.visible = page == "controls"
	_body.get_node("BackButton").visible = page != "main"
	if page == "settings":
		_settings.reload()
	_refresh_more()


func get_page() -> String:
	if _settings.visible:
		return "settings"
	return "controls" if _controls.visible else "main"


func _join_info() -> String:
	return session.transport.get_join_info() if session != null and session.transport != null else ""


func _on_open(_p_data: Dictionary) -> void:
	_show_settings(false)
	var t: Transport = session.transport if session != null else null
	_invite.visible = t != null and t.supports_invites()
	var info := _join_info()
	_join_row.visible = info != ""
	_join_label.text = "Join: " + info
	_save.visible = session != null and session.is_server()


func _on_invite() -> void:
	if session != null and session.transport != null and session.transport.supports_invites():
		session.transport.invite_friends()


func _on_copy() -> void:
	DisplayServer.clipboard_set(_join_info())
	say("Join info copied")


func _on_save() -> void:
	if session == null or not session.is_server() or world == null or world.save_service == null:
		return
	if _save_before_exit():
		say("World saved")


func _save_before_exit() -> bool:
	if session == null or not session.is_server() or world == null:
		return true
	return world.save_service.save_now() == OK


func _quit_to_menu() -> void:
	if _save_before_exit():
		App.leave("", false)


func _on_quit_game() -> void:
	if not _save_before_exit():
		return
	if session != null:
		session.shutdown(false)
	get_tree().quit()
