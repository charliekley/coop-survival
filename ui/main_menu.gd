class_name MainMenu
extends Control
## Main menu: Play Solo, Host/Join via Steam or direct IP, Settings, Quit. World selection for
## Solo/Host. Calls the App API (start_solo / host / join). `show_message` displays errors.

enum Page { MAIN, WORLDS, JOIN_STEAM, JOIN_IP, SETTINGS, CONTROLS }
enum HostMode { SOLO, STEAM, DIRECT }

const STEAM_UNAVAILABLE_TEXT := "Steam unavailable (start Steam / install GodotSteam)"
const STEAM_TOOLTIP_DISABLED := "Steam is not available. Start Steam (and install GodotSteam) to use this."
const MESSAGE_SECONDS := 10.0
## Long notes (after a crash) stay up long enough to read.
const MESSAGE_SECONDS_PER_LETTER := 0.12
const MESSAGE_BACKGROUND := Color(0.02, 0.03, 0.06, 0.88)
const STATUS_POLL_S := 1.0
const COLUMN_WIDTH := 340.0
const PAGE_WIDTH := 640.0
const CONTROLS_HEIGHT := 460.0

var _launching := false
var _page: Page = Page.MAIN
var _host_mode: HostMode = HostMode.SOLO
var _pages: Dictionary = {}  # Page -> Control
var _page_panel: PanelContainer
var _worlds: WorldSelectPanel
var _worlds_title: Label
var _settings: SettingsPanel
var _steam_buttons: Array[Button] = []
var _steam_status: Label
var _message: Label
var _message_timer: float = 0.0
var _poll: float = 0.0
var _name_edit: LineEdit
var _address_edit: LineEdit
var _code_edit: LineEdit


func _ready() -> void:
	theme = UiStyle.get_theme()
	add_child(MenuBackground.new())
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	add_child(margin)
	var root := HBoxContainer.new()
	root.add_theme_constant_override(&"separation", 40)
	margin.add_child(root)
	root.add_child(_build_main_column())
	_page_panel = PanelContainer.new()
	_page_panel.custom_minimum_size.x = PAGE_WIDTH
	_page_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	root.add_child(_page_panel)
	var stack := VBoxContainer.new()
	_page_panel.add_child(stack)
	_pages[Page.WORLDS] = _build_worlds_page()
	_pages[Page.JOIN_STEAM] = _build_join_steam_page()
	_pages[Page.JOIN_IP] = _build_join_ip_page()
	_pages[Page.SETTINGS] = _build_settings_page()
	_pages[Page.CONTROLS] = _build_controls_page()
	for p: Control in _pages.values():
		stack.add_child(p)
	_message = UiStyle.label("", UiStyle.VARIATION_WARN)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_message.offset_left = 48
	_message.offset_right = -48
	_message.offset_top = 8
	var strip := StyleBoxFlat.new()
	strip.bg_color = MESSAGE_BACKGROUND
	strip.set_corner_radius_all(6)
	strip.set_content_margin_all(8)
	_message.add_theme_stylebox_override(&"normal", strip)
	_message.visible = false
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_message)
	_show_page(Page.MAIN)
	_update_steam_state()


func _process(delta: float) -> void:
	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0:
			_message.text = ""
			_message.visible = false
	_poll += delta
	if _poll >= STATUS_POLL_S:
		_poll = 0.0
		_update_steam_state()


## Shows an error / info message at the bottom (e.g. "Could not join: ...").
func show_message(msg: String) -> void:
	if _message == null:
		return
	_message.text = msg
	_message.visible = msg != ""
	_message_timer = maxf(MESSAGE_SECONDS, msg.length() * MESSAGE_SECONDS_PER_LETTER)


func get_message_text() -> String:
	return _message.text if _message != null else ""


func get_page() -> Page:
	return _page


func is_page_visible() -> bool:
	return _page_panel.visible


# --- Building --------------------------------------------------------------------------------------

func _build_main_column() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = COLUMN_WIDTH
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := UiStyle.label("LANDFALL", UiStyle.VARIATION_TITLE)
	title.add_theme_font_size_override(&"font_size", 64)
	col.add_child(title)
	col.add_child(UiStyle.label("Survive. Build. Together.", UiStyle.VARIATION_DIM))
	col.add_child(UiStyle.spacer(false))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Player name"
	_name_edit.max_length = 32
	_name_edit.text = str(Settings.get_value("player_name", ""))
	_name_edit.text_changed.connect(func(t: String) -> void: Settings.set_value("player_name", t.strip_edges()))
	col.add_child(_name_edit)
	col.add_child(_menu_button("Play Solo", func() -> void: _open_worlds(HostMode.SOLO), &"AccentButton"))
	_steam_buttons.append(_menu_button("Host (Steam)", func() -> void: _open_worlds(HostMode.STEAM)))
	col.add_child(_steam_buttons[-1])
	_steam_buttons.append(_menu_button("Join by code (Steam)", func() -> void: _show_page(Page.JOIN_STEAM)))
	col.add_child(_steam_buttons[-1])
	col.add_child(_menu_button("Host (Direct IP)", func() -> void: _open_worlds(HostMode.DIRECT)))
	col.add_child(_menu_button("Join (Direct IP)", func() -> void: _show_page(Page.JOIN_IP)))
	if App.dev_mode_available():
		var dev := _menu_button("Dev Mode", func() -> void: _launch(App.start_dev))
		dev.name = "DevModeButton"
		dev.tooltip_text = "Solo on the dev world with playtest cheats (F6-F12). Not in release builds."
		col.add_child(dev)
	col.add_child(_menu_button("Settings", func() -> void: _show_page(Page.SETTINGS)))
	col.add_child(_menu_button("Controls", func() -> void: _show_page(Page.CONTROLS)))
	col.add_child(_menu_button("Quit", func() -> void: get_tree().quit(), &"DangerButton"))
	_steam_status = UiStyle.label("", UiStyle.VARIATION_SMALL)
	col.add_child(_steam_status)
	return col


## Creates a menu button wired to `on_press`; the caller adds it to a container.
func _menu_button(text: String, on_press: Callable, variation: StringName = &"") -> Button:
	var b := UiStyle.button(text, variation)
	b.pressed.connect(on_press)
	b.custom_minimum_size.y = 40
	return b


func _page_box(title_text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.visible = false
	box.add_child(UiStyle.label(title_text, UiStyle.VARIATION_HEADER))
	return box


func _back_button() -> Button:
	var back := UiStyle.button("Back")
	back.pressed.connect(func() -> void: _show_page(Page.MAIN))
	return back


func _build_worlds_page() -> Control:
	var box := VBoxContainer.new()
	box.visible = false
	_worlds_title = UiStyle.label("", UiStyle.VARIATION_DIM)
	box.add_child(_worlds_title)
	_worlds = WorldSelectPanel.new()
	_worlds.world_chosen.connect(_on_world_chosen)
	box.add_child(_worlds)
	box.add_child(_back_button())
	return box


func _build_join_steam_page() -> Control:
	var box := _page_box("Join by code (Steam)")
	box.add_child(UiStyle.label("Enter the lobby code your friend shared.", UiStyle.VARIATION_DIM))
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "Lobby code"
	box.add_child(_code_edit)
	var join := UiStyle.button("Join", &"AccentButton")
	join.pressed.connect(_on_join_code)
	box.add_child(join)
	_code_edit.text_submitted.connect(func(_t: String) -> void: _on_join_code())
	box.add_child(_back_button())
	return box


func _build_join_ip_page() -> Control:
	var box := _page_box("Join (Direct IP)")
	box.add_child(UiStyle.label("Host address, optionally with :port", UiStyle.VARIATION_DIM))
	_address_edit = LineEdit.new()
	_address_edit.placeholder_text = "127.0.0.1:24565"
	_address_edit.text = str(Settings.get_value("last_join_address", "127.0.0.1"))
	box.add_child(_address_edit)
	var join := UiStyle.button("Join", &"AccentButton")
	join.pressed.connect(_on_join_ip)
	box.add_child(join)
	_address_edit.text_submitted.connect(func(_t: String) -> void: _on_join_ip())
	box.add_child(_back_button())
	return box


func _build_settings_page() -> Control:
	var box := _page_box("Settings")
	_settings = SettingsPanel.new()
	_settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := UiScreen.make_scroll(CONTROLS_HEIGHT)
	scroll.add_child(_settings)
	box.add_child(scroll)
	box.add_child(_back_button())
	return box


func _build_controls_page() -> Control:
	var box := _page_box("Controls")
	var scroll := UiScreen.make_scroll(CONTROLS_HEIGHT)
	scroll.add_child(ControlsList.new())
	box.add_child(scroll)
	box.add_child(_back_button())
	return box


## Opens a page (tests / external callers).
func show_page(page: Page) -> void:
	_show_page(page)


# --- Navigation ------------------------------------------------------------------------------------

func _show_page(page: Page) -> void:
	_page = page
	_page_panel.visible = page != Page.MAIN
	for p: Page in _pages:
		(_pages[p] as Control).visible = p == page
	if page == Page.SETTINGS:
		_settings.reload()
	if page == Page.WORLDS:
		_worlds.refresh()


func _open_worlds(mode: HostMode) -> void:
	_host_mode = mode
	match mode:
		HostMode.SOLO: _worlds_title.text = "Play Solo - choose a world"
		HostMode.STEAM: _worlds_title.text = "Host over Steam - choose a world"
		HostMode.DIRECT: _worlds_title.text = "Host over Direct IP - choose a world"
	_worlds.set_show_port(mode == HostMode.DIRECT)
	_show_page(Page.WORLDS)


func _on_world_chosen(options: Dictionary) -> void:
	await _launch(func() -> Error:
		match _host_mode:
			HostMode.STEAM: return App.host("steam", options)
			HostMode.DIRECT: return App.host("enet", options)
		return App.start_solo(options))


## Runs `start` behind the descent screen.
func _launch(start: Callable) -> void:
	if _launching:
		return
	_launching = true
	var overlay: Descent
	var keep: Array[Resource] = []
	if DisplayServer.get_name() != "headless":
		overlay = Descent.new()
		get_parent().add_child(overlay)
		process_mode = Node.PROCESS_MODE_DISABLED
		hide()
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		var loading := PackedStringArray()
		for path: String in [Session.WORLD_SCENE, App.GAME_UI_SCENE]:
			if ResourceLoader.load_threaded_request(path) == OK:
				loading.append(path)
		for path: String in loading:
			while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				await get_tree().process_frame
			keep.append(ResourceLoader.load_threaded_get(path))
		overlay.advance(0.08)
	var err: Error = start.call()
	if overlay != null:
		overlay.finish(err == OK, App.session.world if err == OK and App.session != null else null)
	keep.clear()


func _on_join_code() -> void:
	var code := _code_edit.text.strip_edges()
	if code == "":
		show_message("Enter a lobby code first.")
		return
	App.join("steam", code)


func _on_join_ip() -> void:
	var addr := _address_edit.text.strip_edges()
	if addr == "":
		show_message("Enter the host address first.")
		return
	Settings.set_value("last_join_address", addr)
	App.join("enet", addr)


# --- Steam state -------------------------------------------------------------------------------------

func get_steam_status_text() -> String:
	if Platform.has_method("get_steam_status_text"):
		return str(Platform.call("get_steam_status_text"))
	return "Steam: connected" if Platform.is_steam_ready() else STEAM_UNAVAILABLE_TEXT


func _update_steam_state() -> void:
	var ready := Platform.is_steam_ready()
	for b: Button in _steam_buttons:
		b.disabled = not ready
		b.tooltip_text = "" if ready else STEAM_TOOLTIP_DISABLED
	_steam_status.text = get_steam_status_text()
	_steam_status.theme_type_variation = UiStyle.VARIATION_GOOD if ready else UiStyle.VARIATION_DIM
