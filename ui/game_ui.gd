class_name GameUI
extends CanvasLayer
## In-game UI root. `App` instantiates this scene and calls `bind_session(session)`.
## Owns the HUD, toasts, death overlay, debug overlay and the mutually exclusive modal screens.
## While a screen is open (or the player is dead) the cursor is visible and the local player's
## `input_locked` is set; closing restores mouse capture.

const SCREEN_SCRIPTS: Array[GDScript] = [
	preload("res://ui/screens/inventory_screen.gd"),
	preload("res://ui/screens/crafting_screen.gd"),
	preload("res://ui/screens/build_menu_screen.gd"),
	preload("res://ui/screens/research_screen.gd"),
	preload("res://ui/screens/mod_screen.gd"),
	preload("res://ui/screens/base_screen.gd"),
	preload("res://ui/screens/logistics_screen.gd"),
	preload("res://ui/screens/genetics_screen.gd"),
	preload("res://ui/screens/map_screen.gd"),
	preload("res://ui/screens/logs_screen.gd"),
	preload("res://ui/screens/container_screen.gd"),
	preload("res://ui/screens/machine_screen.gd"),
	preload("res://ui/screens/vehicle_screen.gd"),
	preload("res://ui/screens/pause_screen.gd"),
]
const TOAST_MARGIN := 16
const TOP_RIGHT_OFFSET_Y := 56

## Death cause id -> short reason in teammate toasts.
const TEAMMATE_CAUSES: Dictionary = {"suffocation": "out of oxygen", "dehydration": "thirst", "starvation": "hunger", "creature": "creature attack"}
var session: Session
var world: World
var player: Player

var _root: Control
var _hud: Hud
var _toasts: ToastHost
var _death: DeathOverlay
var _debug: DebugOverlay
var _cheats: DevCheats
var _screens: Dictionary = {}  # screen_id -> UiScreen
var _owns_pause := false
var _current: UiScreen
var _dead: bool = false
var _connecting: Label
var _player_hooked: bool = false
var _biome_watch: BiomeWatch


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UiStyle.get_theme()
	add_child(_root)
	_hud = Hud.new()
	_hud.visible = false
	_root.add_child(_hud)
	_toasts = ToastHost.new()
	_toasts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.offset_top = TOP_RIGHT_OFFSET_Y
	_toasts.offset_right = -TOAST_MARGIN
	_root.add_child(_toasts)
	_debug = DebugOverlay.new()
	_debug.position = Vector2(TOAST_MARGIN, TOAST_MARGIN)
	_root.add_child(_debug)
	_death = DeathOverlay.new()
	_death.respawn_pressed.connect(_on_respawn)
	_root.add_child(_death)
	_connecting = UiStyle.label("Connecting...", UiStyle.VARIATION_HEADER)
	_connecting.set_anchors_preset(Control.PRESET_CENTER)
	_connecting.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.add_child(_connecting)
	if session != null:
		_start_binding()


## App entry point.
func bind_session(s: Session) -> void:
	session = s
	if is_inside_tree():
		_start_binding()


## Show an error / info message (also usable before the world exists).
func show_message(msg: String) -> void:
	if _toasts != null:
		_toasts.push(msg, ToastHost.Kind.WARN)


func get_hud() -> Hud:
	return _hud


func get_toasts() -> ToastHost:
	return _toasts


func get_screen(screen_id: String) -> UiScreen:
	return _screens.get(screen_id)


func get_current_screen() -> UiScreen:
	return _current


func is_screen_open() -> bool:
	return _current != null


func _start_binding() -> void:
	_debug.session = session
	if _cheats == null:
		_cheats = DevCheats.new()
		_cheats.name = "DevCheats"
		add_child(_cheats)
	_cheats.session = session
	_cheats.enabled = App.cheats_enabled()
	session.player_joined.connect(_on_player_joined)
	session.player_left.connect(_on_player_left)
	if session.world != null:
		_bind_world(session.world)
	else:
		session.world_created.connect(_bind_world)


func _bind_world(w: World) -> void:
	world = w
	if world.is_configured():
		_on_configured()
	else:
		world.configured.connect(_on_configured, CONNECT_ONE_SHOT)


func _on_configured() -> void:
	_connecting.visible = false
	_hud.visible = true
	_hud.bind(world)
	for script: GDScript in SCREEN_SCRIPTS:
		var screen := script.new() as UiScreen
		_root.add_child(screen)
		screen.setup(world, session)
		if screen is MapScreen:
			(screen as MapScreen).get_map().waypoint_changed.connect(_hud.get_compass().set_waypoint)
		screen.close_requested.connect(close_screen)
		screen.toast.connect(func(t: String) -> void: _toasts.push(t))
		_screens[screen.screen_id] = screen
	world.ui_requested.connect(_on_ui_requested)
	_connect_toasts()
	if world.survival != null:
		world.survival.stats_changed.connect(_on_stats_changed)
		world.survival.anyone_died.connect(_on_anyone_died)
	if world.time_service != null:
		world.time_service.dusk_warning.connect(func() -> void:
			_toasts.push("Dusk: night falls soon. Head for shelter or a Glow Lamp.", ToastHost.Kind.WARN))
		world.time_service.phase_changed.connect(func(night: bool) -> void:
			if night:
				_toasts.push("Night: predators are hunting. Stay in a closed base, a lamp's light, or sleep in a cot.", ToastHost.Kind.WARN)
			else:
				_toasts.push("Dawn: the predators retreat.", ToastHost.Kind.INFO))
		world.survival.respawn_point_set.connect(func(key: String, _id: int) -> void:
			if _is_local(key):
				_toasts.push("Respawn point set: you'll wake up at this cot", ToastHost.Kind.GOOD))
		var local_stats: Dictionary = world.survival.get_local_stats()
		_death.set_cause(str(local_stats.get("cause", "")))
		_set_dead(bool(local_stats.get("dead", false)))
	if world.players != null:
		world.players.local_player_spawned.connect(_hook_player)
		var p := world.players.get_local_player()
		if p != null:
			_hook_player(p)


func _hook_player(p: Player) -> void:
	if _player_hooked:
		return
	_player_hooked = true
	player = p
	_hud.bind_player(p)
	_biome_watch = BiomeWatch.new()
	_biome_watch.name = "BiomeWatch"
	_biome_watch.world = world
	_biome_watch.player = p
	_biome_watch.biome_entered.connect(func(b: int) -> void:
		_toasts.push("Entering the %s" % BiomeMap.display_name(b), ToastHost.Kind.INFO))
	add_child(_biome_watch)
	_apply_input_state()


func _connect_toasts() -> void:
	if world.inventory != null:
		world.inventory.items_received.connect(_on_items_received)
		world.inventory.items_overflowed.connect(_on_items_overflowed)
	if world.unlocks != null:
		world.unlocks.scan_completed.connect(_on_scan_completed)
	if world.crafting != null:
		world.crafting.craft_finished.connect(_on_craft_finished)
		world.crafting.craft_failed.connect(_on_craft_failed)
	if world.story != null:
		world.story.log_collected.connect(_on_log_collected)
	if world.time_service != null:
		world.time_service.sleep_changed.connect(_on_sleep_changed)
		world.time_service.storm_changed.connect(_on_storm_changed)
	if world.players != null:
		world.players.pinged.connect(_on_pinged)


# --- Toast sources ---------------------------------------------------------------------------------

func _on_sleep_changed(sleeping: int, needed: int) -> void:
	if sleeping <= 0:
		return
	if sleeping < needed:
		_toasts.push("Sleeping %d/%d - waiting for everyone to get in a cot" % [sleeping, needed])

const STORM_TOASTS: Dictionary = {
	StormCycle.Phase.WARNING: "Dust storm incoming! Get to shelter, air or a tether line",
	StormCycle.Phase.STORM: "Dust storm: oxygen drains faster outside, and stalkers hunt in the dust",
	StormCycle.Phase.CLEAR: "The dust storm has passed",
}


func _on_storm_changed(phase: int) -> void:
	_toasts.push(str(STORM_TOASTS.get(phase, "")))


func _is_local(key: String) -> bool:
	return key == world.local_player_key()


func _on_items_received(key: String, item_id: String, count: int) -> void:
	if _is_local(key):
		_toasts.push("+%d %s" % [count, Content.item_name(item_id)], ToastHost.Kind.GOOD)


func _on_items_overflowed(key: String, item_id: String, count: int) -> void:
	if _is_local(key):
		_toasts.push("Backpack full: %d %s dropped at your feet" % [count, Content.item_name(item_id)], ToastHost.Kind.WARN)


func _on_scan_completed(key: String, scannable_id: String, unlocked: PackedStringArray) -> void:
	if not _is_local(key):
		return
	var def := Content.get_scannable(scannable_id)
	if scannable_id.begins_with("bio_") and def != null:
		_toasts.push(def.display_name+"   /   Field guide", ToastHost.Kind.GOOD)
		return
	_toasts.push("Scan complete: %s" % (def.display_name if def != null and def.display_name != "" else scannable_id), ToastHost.Kind.GOOD)
	for bp_id: String in unlocked:
		if bp_id == "bp_fabricator":
			_toasts.push("Survey map online   ·   M", ToastHost.Kind.GOOD)
		var bp := Content.get_blueprint(bp_id)
		_toasts.push("Blueprint unlocked: %s" % (bp.display_name if bp != null and bp.display_name != "" else bp_id), ToastHost.Kind.GOOD)


func _on_craft_finished(key: String, recipe_id: String) -> void:
	if not _is_local(key):
		return
	if recipe_id == "scanner":
		_toasts.push("Compass online", ToastHost.Kind.GOOD)
		return
	var r := Content.get_recipe(recipe_id)
	_toasts.push("Crafted: %s" % (UiStyle.format_items(r.outputs) if r != null else recipe_id), ToastHost.Kind.GOOD)


func _on_craft_failed(key: String, recipe_id: String, reason: String) -> void:
	if _is_local(key):
		_toasts.push("Craft failed (%s): %s" % [recipe_id, reason], ToastHost.Kind.BAD)


func _on_log_collected(key: String, log_id: String) -> void:
	if _is_local(key):
		var def := Content.get_log(log_id)
		if def != null and StoryService.DISCOVERY_ARCS.has(def.arc):
			_toasts.push("Survey  /  %s" % def.display_name, ToastHost.Kind.GOOD)
			if def.arc == StoryService.SURVEY_ARC and world.survival != null:
				var count := world.story.survey_count(key)
				var reward: String = world.survival.survey_rewards().get(count, "")
				if reward != "":
					_toasts.push("Suit upgrade  /  " + reward, ToastHost.Kind.GOOD)
			return
		if def != null and def.arc == "radio":
			_toasts.push("SUN    “I can hear the little fan in your hand.”" if log_id == "log_first_call" else "SUN    “Try the stone near you. I’ll knock.”")
			return
		_toasts.push("Log collected: %s" % (def.display_name if def != null and def.display_name != "" else log_id), ToastHost.Kind.INFO)
		if def != null and def.auto_open:
			open_screen("log", {"log_id": log_id})


func _on_player_joined(info: PlayerInfo) -> void:
	if info.player_key != session.local_player_key():
		_toasts.push("%s joined" % info.display_name)


func _on_pinged(key: String, _pos: Vector3) -> void:
	if not _is_local(key):
		var p := world.players.get_player_by_key(key)
		_toasts.push("%s marked a spot (see compass)" % (p.display_name if p != null else "Someone"))


func _on_anyone_died(key: String, cause: String) -> void:
	if _is_local(key):
		return
	var who := world.players.get_player_by_key(key) if world.players != null else null
	var nm := who.display_name if who != null else "A teammate"
	var why: String = TEAMMATE_CAUSES.get(cause, "")
	_toasts.push("%s died%s. Their backpack is on your compass." % [nm, (" (" + why + ")") if why != "" else ""], ToastHost.Kind.BAD)


func _on_player_left(info: PlayerInfo) -> void:
	_toasts.push("%s left" % info.display_name)


# --- Death -------------------------------------------------------------------------------------------

func _on_stats_changed(key: String, stats: Dictionary) -> void:
	if _is_local(key):
		_death.set_cause(str(stats.get("cause", "")))
		_set_dead(bool(stats.get("dead", false)))


func _set_dead(dead: bool) -> void:
	if dead == _dead:
		return
	_dead = dead
	_death.visible = dead
	if dead and world != null and world.survival != null:
		_death.set_respawn_at_cot(world.survival.get_local_respawn_cot_pos() != Vector3.INF)
	if dead:
		close_screen()
	_apply_input_state()


func _on_respawn() -> void:
	if world != null and world.survival != null:
		world.survival.request_respawn()


# --- Screens -----------------------------------------------------------------------------------------

func _on_ui_requested(kind: String, req: Dictionary) -> void:
	match kind:
		"message":
			_toasts.push(str(req.get("text", "")))
		"crafting", "container", "machine", "log", "build_menu":
			open_screen(kind, req)
		_:
			if _screens.has(kind):
				open_screen(kind, req)


## Opens a screen by id (closing any other). Unknown ids are ignored.
func open_screen(screen_id: String, req: Dictionary = {}) -> void:
	var screen: UiScreen = _screens.get(screen_id)
	if screen == null or _dead:
		return
	if _current != null and _current != screen:
		_current.close()
	_current = screen
	screen.open(req)
	_apply_input_state()


func close_screen() -> void:
	if _current != null:
		_current.close()
		_current = null
	_apply_input_state()


func toggle_screen(screen_id: String) -> void:
	if _current != null and _current.screen_id == screen_id:
		close_screen()
	else:
		open_screen(screen_id)


func _apply_input_state() -> void:
	# Give solo players time to read. Fabrication and other machine screens stay live.
	var reading := _current != null and _current.screen_id in ["pause", "map", "log"]
	var stop := reading and is_instance_valid(session) and session.mode == Session.Mode.SOLO
	if stop and not get_tree().paused:
		_owns_pause = true
		get_tree().paused = true
	elif not stop and _owns_pause:
		_owns_pause = false
		get_tree().paused = false
	var need_cursor := _current != null or _dead
	if player != null and is_instance_valid(player):
		player.input_locked = need_cursor
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if need_cursor else Input.MOUSE_MODE_CAPTURED


const TOGGLE_ACTIONS: Dictionary = {"inventory": "inventory", "build_menu": "build_menu", "research": "research", "logs": "log", "map": "map"}


func _input(event: InputEvent) -> void:
	if world == null or not world.is_configured() or not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("toggle_debug"):
		_debug.visible = not _debug.visible
		_hud.set_debug_gap(DebugOverlay.HEIGHT if _debug.visible else 0.0)
		return
	if event.is_action_pressed("pause"):
		if _current != null:
			close_screen()
		elif world.building != null and world.building.is_placing():
			world.building.cancel_placement()
		elif not _dead:
			open_screen("pause")
		get_viewport().set_input_as_handled()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	for action: String in TOGGLE_ACTIONS:
		if event.is_action_pressed(action):
			toggle_screen(str(TOGGLE_ACTIONS[action]))
			get_viewport().set_input_as_handled()
			return


func _exit_tree() -> void:
	if _owns_pause:
		get_tree().paused = false
	if player != null and is_instance_valid(player):
		player.input_locked = false
