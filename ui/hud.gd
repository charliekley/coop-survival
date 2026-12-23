class_name Hud
extends Control
## Always-on HUD: stat bars, breathable indicator, hotbar, crosshair + interaction prompt, clock,
## scan progress, damage vignette, placement hint. Reads services only; never mutates state.
## GameUI calls `bind(world)` once the world is configured and `bind_player(player)` when the
## local player exists.

const POLL_INTERVAL := 0.25
const SCAN_HIDE_DELAY_S := 0.8
const VIGNETTE_PEAK_ALPHA := 0.75
const VIGNETTE_FADE_S := 0.6
const MARGIN := 16
const STAT_KEYS: Array[Dictionary] = [
	{"key": "health", "max": "max_health", "caption": "Health", "color": UiStyle.COLOR_HEALTH},
	{"key": "oxygen", "max": "max_oxygen", "caption": "Oxygen", "color": UiStyle.COLOR_OXYGEN},
	{"key": "hunger", "max": "", "caption": "Hunger", "color": UiStyle.COLOR_HUNGER},
	{"key": "thirst", "max": "", "caption": "Thirst", "color": UiStyle.COLOR_THIRST},
]
const STAT_DEFAULT_MAX := 100.0
## Responsive top/bottom rows (windows narrower than ~1500 px): minimum gap between the corner panels
## and the centred compass / hotbar, and the narrowest the compass, directive card and stat bars get.
const LAYOUT_GAP := 12.0
const COMPASS_MIN_WIDTH := 420.0
const DIRECTIVE_MIN_WIDTH := 300.0
const STAT_BAR_MIN_WIDTH := 120.0
const PLACEMENT_HINT := "LMB place  |  R rotate  |  RMB cancel  |  Ctrl+Z undo (12s)"
const PLACEMENT_HINT_CARRIED := "LMB place  |  R rotate  |  RMB cancel"

var world: World
var player: Player

var _bars: Dictionary = {}  # key -> StatBar
var _stamina_bar: StatBar
var _recovery: Label
var _compass: Compass
var _gauge: VehicleGauge
var _drone_gauge: DroneGauge
var _drone_overlay: DroneOverlay
var _objectives: ObjectivePanel
## Keeps the top-left cards below the F3 overlay while it is on.
var _debug_gap: Control
var _directives: DirectivePanel
var _stats_box: VBoxContainer
var _air_label: Label
var _hotbar: Hotbar
var _prompt: Label
var _tracked: Label
var _clock: Label
var _scan_box: HBoxContainer
var _scan_label: Label
var _reticle: SurveyReticle
var _scan_hide_at: float = 0.0
var _vignette: TextureRect
var _vignette_tween: Tween
var _placement: Label
var _last_health: float = -1.0
var _poll_accum: float = 0.0
var _aim: Interactable
var _stats_seen: bool = false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	resized.connect(_fit_layout)


## Keeps the top-left directive card clear of the compass and the bottom-left stats clear of the
## hotbar on small windows (1280x720): shrinks the compass first, then the card / stat bars.
func _fit_layout() -> void:
	var w := size.x
	if w <= 0.0:
		return
	var corner := float(MARGIN) + DirectivePanel.WIDTH + LAYOUT_GAP
	var compass_w := clampf(w - 2.0 * corner, COMPASS_MIN_WIDTH, Compass.WIDTH)
	_compass.custom_minimum_size.x = compass_w
	_compass.size.x = compass_w
	var card_w := maxf((w - compass_w) * 0.5 - float(MARGIN) - LAYOUT_GAP, DIRECTIVE_MIN_WIDTH)
	_directives.set_panel_width(card_w)
	_objectives.custom_minimum_size.x = minf(card_w, ObjectivePanel.WIDTH)
	var hotbar_w := _hotbar.get_combined_minimum_size().x
	var stats_room := (w - hotbar_w) * 0.5 - float(MARGIN) - LAYOUT_GAP
	var bars: Array[StatBar] = [_stamina_bar]
	for b: StatBar in _bars.values():
		bars.append(b)
	for b: StatBar in bars:
		b.set_bar_width(maxf(stats_room - b.get_chrome_width() - 14.0, STAT_BAR_MIN_WIDTH))


## Screen rects of the corner and centre blocks (layout checks).
func get_layout_rects() -> Dictionary:
	return {"compass": _compass.get_global_rect(), "directive": _directives.get_global_rect(),
		"stats": _stats_box.get_global_rect(), "hotbar": _hotbar.get_global_rect()}


func _build() -> void:
	_vignette = TextureRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_vignette.texture = make_vignette_texture()
	_vignette.modulate.a = 0.0
	add_child(_vignette)
	_drone_overlay = DroneOverlay.new()
	add_child(_drone_overlay)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, MARGIN)
	add_child(margin)

	# Bottom-left: stats.
	var plate := PanelContainer.new()
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	plate.size_flags_vertical = Control.SIZE_SHRINK_END
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.02, 0.055, 0.085, 0.72)
	fill.set_corner_radius_all(6)
	fill.set_content_margin_all(7)
	plate.add_theme_stylebox_override("panel", fill)
	margin.add_child(plate)
	var bl := VBoxContainer.new()
	bl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bl.size_flags_vertical = Control.SIZE_SHRINK_END
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(bl)
	_air_label = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_air_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bl.add_child(_air_label)
	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override(&"separation", 4)
	_stats_box.visible = false
	bl.add_child(_stats_box)
	for def: Dictionary in STAT_KEYS:
		var bar := StatBar.new()
		_stats_box.add_child(bar)
		bar.setup(str(def["caption"]), def["color"] as Color)
		_bars[str(def["key"])] = bar
	# Stamina is local to the player (not a server stat): shown only while it isn't full.
	_stamina_bar = StatBar.new()
	bl.add_child(_stamina_bar)
	_stamina_bar.setup("Stamina", UiStyle.COLOR_STAMINA)
	_stamina_bar.visible = false

	# Top-left: the pod computer's directive while the first-steps chain runs, then the guided objective.
	var tl := VBoxContainer.new()
	tl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(tl)
	_debug_gap = Control.new()
	_debug_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_gap.hide()
	tl.add_child(_debug_gap)
	_directives = DirectivePanel.new()
	tl.add_child(_directives)
	_objectives = ObjectivePanel.new()
	tl.add_child(_objectives)

	# Bottom-center: hotbar.
	_hotbar = Hotbar.new()
	_hotbar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hotbar.size_flags_vertical = Control.SIZE_SHRINK_END
	margin.add_child(_hotbar)

	# Bottom-right: the vehicle readout, while seated.
	_gauge = VehicleGauge.new()
	_gauge.size_flags_horizontal = Control.SIZE_SHRINK_END
	_gauge.size_flags_vertical = Control.SIZE_SHRINK_END
	margin.add_child(_gauge)
	# The same corner while flying a recon drone.
	_drone_gauge = DroneGauge.new()
	_drone_gauge.size_flags_horizontal = Control.SIZE_SHRINK_END
	_drone_gauge.size_flags_vertical = Control.SIZE_SHRINK_END
	margin.add_child(_drone_gauge)
	_drone_overlay.gauge = _drone_gauge

	# Top-right: clock. Top-center: scan bar.
	_clock = UiStyle.label("")
	_clock.size_flags_horizontal = Control.SIZE_SHRINK_END
	_clock.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	margin.add_child(_clock)
	_tracked = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_tracked.hide()
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.add_child(_tracked)
	card.hide()
	tl.add_child(card)
	var top := VBoxContainer.new()
	top.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_theme_constant_override(&"separation", 20)
	top.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(top)
	_compass = Compass.new()
	_compass.hide()
	top.add_child(_compass)
	_recovery = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_recovery.add_theme_color_override(&"font_color", UiStyle.COLOR_AMBER)
	_recovery.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_recovery.hide()
	top.add_child(_recovery)
	_scan_box = HBoxContainer.new()
	_scan_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_scan_box.visible = false
	top.add_child(_scan_box)
	_scan_label = UiStyle.label("Scanning")
	_scan_box.add_child(_scan_label)

	_reticle = SurveyReticle.new()
	add_child(_reticle)
	_prompt = UiStyle.label("")
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.offset_top = 32.0
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_theme_constant_override(&"outline_size", 5)
	_prompt.add_theme_color_override(&"font_outline_color", Color(0.01, 0.025, 0.05, 0.90))
	add_child(_prompt)

	# Placement hint bar above the hotbar.
	_placement = UiStyle.label(PLACEMENT_HINT, UiStyle.VARIATION_WARN)
	_placement.visible = false
	_placement.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_placement.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_placement.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_placement.offset_top = -130
	_placement.offset_bottom = -84
	_placement.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placement.add_theme_constant_override(&"outline_size", 5)
	add_child(_placement)


## Radial transparent-centre red vignette.
static func make_vignette_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.55, 1.0])
	g.colors = PackedColorArray([Color(0.9, 0.05, 0.05, 0.0), Color(0.9, 0.05, 0.05, 1.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t


func bind(p_world: World) -> void:
	world = p_world
	_compass.world = world
	_hotbar.setup(world)
	_gauge.setup(world)
	_drone_gauge.setup(world)
	_drone_overlay.world = world
	if world.power != null:
		world.power.drones.local_drone_changed.connect(_on_local_drone)
	if world.survival != null:
		world.survival.stats_changed.connect(_on_stats_changed)
		_apply_stats(world.survival.get_local_stats())
	if world.unlocks != null:
		world.unlocks.scan_progress.connect(_on_scan_progress)
	if world.creatures != null and world.creatures.giant != null:
		world.creatures.giant.aim_changed.connect(_on_giant_aimed)
	_poll()


func bind_player(p: Player) -> void:
	player = p
	_compass.player = p
	_hotbar.bind_player(p)
	if not p.aim_target_changed.is_connected(_on_aim_changed):
		p.aim_target_changed.connect(_on_aim_changed)
	_on_aim_changed(p.get_aim_target())


func get_hotbar() -> Hotbar:
	return _hotbar


func get_stat_bar(key: String) -> StatBar:
	return _bars.get(key)


func get_clock_text() -> String:
	return _clock.text


func get_prompt_text() -> String:
	return _prompt.text


func is_placement_hint_visible() -> bool:
	return _placement.visible


func _process(delta: float) -> void:
	if world == null:
		return
	_update_stamina()
	if _scan_box.visible and Time.get_ticks_msec() * 0.001 > _scan_hide_at:
		_scan_box.visible = false
		_reticle.set_progress(-1.0)
	_poll_accum += delta
	if _poll_accum >= POLL_INTERVAL:
		_poll_accum = 0.0
		_poll()


## Directive line while the pod chain runs (the objective card waits until it is finished); both and
## their compass marker are hidden with the `show_hints` setting off.
func _update_guidance() -> void:
	var key := world.local_player_key()
	var directive_active := _directives.refresh(world, key)
	_objectives.refresh(world, key)
	var hints := bool(Settings.get_value(DirectivePanel.SETTING_KEY, true))
	if directive_active or not hints:
		_objectives.visible = false
	var poi := ""
	var label := ""
	_compass.objective_at = Vector3.INF
	if hints and directive_active:
		var d := world.story.directives.get_current(key)
		poi = DirectivePanel.destination(world, d)
		_compass.objective_at = DirectivePanel.exact_spot(world, d)
		label = d.poi_label if poi == d.poi else ""
	elif hints and _objectives.get_current() != null:
		poi = _objectives.get_current().poi
		label = _objectives.get_current().poi_label
	_compass.objective_poi = poi
	_compass.objective_label = label if label != "" else poi.capitalize()


func _update_stamina() -> void:
	if player == null or not is_instance_valid(player):
		_stamina_bar.visible = false
		return
	var full := player.stamina >= player.stamina_max
	_stamina_bar.visible = not full
	if not full:
		_stamina_bar.set_value(player.stamina, player.stamina_max, "")


func get_compass() -> Compass:
	return _compass


func get_drone_gauge() -> DroneGauge:
	return _drone_gauge


## The hotbar does nothing up there, so it makes room.
func _on_local_drone(d: Drone) -> void:
	_hotbar.visible = d == null
	_drone_gauge.refresh()
	_update_prompt()


func get_vehicle_gauge() -> VehicleGauge:
	return _gauge


func set_debug_gap(height: float) -> void:
	_debug_gap.custom_minimum_size.y = height
	_debug_gap.visible = height > 0.0


func get_objective_panel() -> ObjectivePanel:
	return _objectives


func get_directive_panel() -> DirectivePanel:
	return _directives


func get_stamina_bar() -> StatBar:
	return _stamina_bar


func _poll() -> void:
	if world == null:
		return
	_compass.visible = world.story != null and world.story.compass_online(world.local_player_key())
	_update_guidance()
	_update_recovery()
	_track_recipe()
	if world.time_service != null:
		_clock.text = "Day %d   %s" % [world.time_service.day, world.time_service.get_clock_string()]
		if world.survival != null and world.survival.is_relaxed():
			_clock.text += "   Relaxed"
	if player != null and is_instance_valid(player):
		var draining := world.survival != null and float(world.survival.get_local_stats().get("o2_rate", 0.0)) > 0.0
		var sheltered := world.is_sheltered(player.global_position)
		var warn := draining
		var parts := PackedStringArray()
		if draining:
			parts.append("Tank active")
		if sheltered:
			parts.append("Sheltered")
		if world.time_service != null and world.time_service.storm.phase != StormCycle.Phase.CLEAR:
			parts.append("DUST STORM" if world.time_service.is_storm() else "Storm incoming")
		elif world.time_service != null and not sheltered:
			var sky := world.time_service.weather.name_at(player.global_position)
			if sky != "":
				parts.append(sky)
		if world.survival != null:
			var fed := float(world.survival.get_local_stats().get("well_fed", 0.0))
			if fed > 0.0:
				parts.append("Well fed %d:%02d" % [int(fed) / 60, int(fed) % 60])
			var hazards := world.survival.hazard_lines(world.survival.get_local_stats())
			parts.append_array(hazards)
			warn = warn or not hazards.is_empty()
		_air_label.visible = not parts.is_empty()
		_air_label.text = " | ".join(parts)
		_air_label.theme_type_variation = UiStyle.VARIATION_WARN if warn else UiStyle.VARIATION_GOOD
	if world.building != null:
		_placement.visible = world.building.is_placing()
		if _placement.visible:
			var hint := "LMB move  |  R rotate  |  RMB cancel" if world.building.is_moving() else PLACEMENT_HINT
			var placing := Content.get_build_piece(world.building.get_placing_piece())
			if placing != null and placing.deploy_item != "":
				hint = PLACEMENT_HINT_CARRIED
			_placement.text = world.building.placement_summary() + "\n" + hint
	_update_prompt()


# --- Stats ---------------------------------------------------------------------------------------

func _on_stats_changed(key: String, stats: Dictionary) -> void:
	if key == world.local_player_key():
		_apply_stats(stats)


func _apply_stats(stats: Dictionary) -> void:
	_stats_seen = not stats.is_empty()
	_stats_box.visible = _stats_seen
	if not _stats_seen:
		return
	for def: Dictionary in STAT_KEYS:
		var k := str(def["key"])
		var max_key := str(def["max"])
		var max_v := float(stats.get(max_key, STAT_DEFAULT_MAX)) if max_key != "" else STAT_DEFAULT_MAX
		var v := float(stats.get(k, 0.0))
		var text := ""
		if k == "oxygen":
			var secs := world.survival.oxygen_seconds(v) if world != null and world.survival != null else v
			if float(stats.get("o2_rate", 0.0)) > 0.0:
				secs = v / float(stats["o2_rate"])
				text = "%ds" % int(ceilf(secs))
			else:
				text = "%d%%" % roundi(v * 100.0 / maxf(1.0, max_v))
			(_bars[k] as StatBar).visible = v < max_v or float(stats.get("o2_rate", 0.0)) > 0.0
		elif k in ["hunger", "thirst"]:
			(_bars[k] as StatBar).visible = v < max_v * 0.85
		(_bars[k] as StatBar).set_value(v, max_v, text)
	var health := float(stats.get("health", 0.0))
	if _last_health >= 0.0 and health < _last_health:
		flash_damage()
	_last_health = health


func flash_damage() -> void:
	if _vignette_tween != null:
		_vignette_tween.kill()
	_vignette.modulate.a = VIGNETTE_PEAK_ALPHA
	if is_inside_tree():
		_vignette_tween = create_tween()
		_vignette_tween.tween_property(_vignette, "modulate:a", 0.0, VIGNETTE_FADE_S)


func get_vignette_alpha() -> float:
	return _vignette.modulate.a


# --- Interaction prompt ----------------------------------------------------------------------------

func _on_aim_changed(target: Interactable) -> void:
	_aim = target
	_update_prompt()


func _on_giant_aimed(_aimed: bool) -> void:
	_update_prompt()


## The horizon giant has no body to aim at; its own prompt shows while nothing nearer is aimed at.
func _giant_prompt() -> String:
	if world == null or world.creatures == null or world.creatures.giant == null or not world.creatures.giant.aimed \
			or _placement.visible or player == null or is_instance_valid(_aim):
		return ""
	var def := Content.get_scannable(HorizonGiant.SCANNABLE_ID)
	if world.unlocks.has_scanned_instance(world.local_player_key(), HorizonGiant.SCANNABLE_ID):
		return def.display_name + "   /   Scanned"
	return "[Hold LMB] Scan " + def.display_name


func _update_prompt() -> void:
	var riding := player != null and is_instance_valid(player) and (player.is_riding() or player.is_remote())
	_reticle.visible = not riding
	if riding:
		_prompt.text = ""
		return
	var far := _giant_prompt()
	if far != "":
		_prompt.text = far
		_reticle.set_target(true)
		return
	if _placement.visible or _aim == null or not is_instance_valid(_aim) or player == null:
		_prompt.text = ""
		_reticle.set_target(false)
		return
	var lines := PackedStringArray()
	var p := _aim.get_prompt(player)
	if p != "":
		lines.append("[E] " + p)
	var machine := _aim.get_parent() as Machine
	if machine != null and world != null and player.held_item_id == world.building.config.build_tool_item and world.building.can_select_machine(machine.entity_id, player.player_key):
		lines.append("[Shift+" + ControlsList.keys_for("deconstruct") + "] Move")
	var u := _aim.get_use_prompt(player, player.held_item_id)
	var sc := Scannable.find_for(_aim.get_parent())
	if sc != null and world != null:
		var name_def := Content.get_scannable(sc.scannable_id)
		var item := Content.get_item(player.held_item_id)
		var equipped := item != null and item.tool_kind == UnlockService.SCANNER_TOOL_KIND
		var scanned := world.unlocks.has_scanned_instance(world.local_player_key(), sc.scannable_id if sc.scannable_id.begins_with("bio_") else sc.instance_key)
		if equipped or _aim is ScanInteractable:
			var title := name_def.display_name if name_def else sc.scannable_id
			if scanned:
				lines.append(title + "   /   Scanned")
			elif equipped:
				lines.append("[Hold LMB] Scan " + title)
			else:
				lines.append(title + "   ·   Unscanned")
			u = ""
	if u != "":
		var node_aim := _aim as NodeInteractable
		lines.append(u if node_aim != null and node_aim.is_refused(player.held_item_id) else "[LMB] " + u)
	_reticle.set_target(not lines.is_empty())
	_prompt.text = "\n".join(lines)


# --- Scanning ----------------------------------------------------------------------------------------

func _on_scan_progress(scannable_id: String, fraction: float) -> void:
	var active := fraction >= 0.0 and fraction < 1.0
	_reticle.set_progress(fraction if active else -1.0)
	_scan_box.visible = active
	if not active:
		return
	var def := Content.get_scannable(scannable_id)
	_scan_label.text = "Scanning %s" % (def.display_name if def != null and def.display_name != "" else scannable_id)
	_scan_hide_at = Time.get_ticks_msec() * 0.001 + SCAN_HIDE_DELAY_S


## Suit distress receiver only. It reveals no headings or unrelated objectives.
func _update_recovery() -> void:
	_recovery.hide()
	if _compass.visible or not is_instance_valid(player) or world.survival == null:
		return
	var best := INF
	var nearest := Vector3.ZERO
	for pos in world.survival.get_backpack_positions():
		var d := player.global_position.distance_squared_to(pos)
		if d < best:
			best = d
			nearest = pos
	if not is_finite(best):
		return
	var angle := Compass.relative_bearing(player.rotation.y, player.global_position, nearest)
	var direction := "Ahead"
	if absf(angle) > 2.65:
		direction = "Behind"
	elif absf(angle) > 0.24:
		direction = "Left" if angle > 0 else "Right"
	if best < 4.0:
		direction = "Nearby"
	_recovery.text = "Backpack   ·   %d m   ·   %s" % [roundi(sqrt(best)), direction]
	_recovery.show()


func _track_recipe() -> void:
	_tracked.hide()
	_tracked.get_parent().hide()
	if world.crafting == null or world.crafting.pinned_recipe.is_empty():
		return
	var recipe := Content.get_recipe(world.crafting.pinned_recipe)
	var inv := world.inventory.get_local_inventory()
	if recipe == null or inv == null:
		return
	var lines := PackedStringArray([PdaCatalog.recipe_title(recipe)])
	for item: String in recipe.inputs:
		var count := inv.count_of(item)
		var need := int(recipe.inputs[item])
		if count < need:
			lines.append("%s    %d / %d" % [Content.item_name(item), count, need])
	if lines.size() == 1:
		lines.append("Materials ready")
	_tracked.text = "\n".join(lines)
	_tracked.get_parent().show()
	_tracked.show()
