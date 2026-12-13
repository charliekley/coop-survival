class_name MapScreen
extends UiScreen
## World map (M): baked hill-shaded terrain with paths, POIs, structures, beacons, backpacks and
## players. The terrain is baked on first open (deterministic per seed, so every peer gets the same map).

var _map: WorldMap
var _coords: Label
var _row: HBoxContainer
var _offline: Label
var _coverage: Label
var _minerals: OptionButton
var _relay_time := 0.0


func _init() -> void:
	screen_id = "map"
	title = "Map"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	_offline = UiStyle.label("", UiStyle.VARIATION_HEADER)
	_offline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offline.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_offline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_offline)
	var row := HBoxContainer.new()
	_row = row
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(row)
	_map = WorldMap.new()
	_map.world = world
	row.add_child(_map)
	var legend := VBoxContainer.new()
	legend.custom_minimum_size.x = 260
	row.add_child(legend)
	_coverage = UiStyle.label("", UiStyle.VARIATION_HEADER)
	legend.add_child(_coverage)
	var buttons := HBoxContainer.new()
	legend.add_child(buttons)
	var local := UiStyle.button("Near me")
	local.pressed.connect(_center_here)
	buttons.add_child(local)
	var all := UiStyle.button("Whole map")
	all.pressed.connect(_map.reset_view)
	buttons.add_child(all)
	legend.add_child(UiStyle.label("North up   ·   Scroll to zoom   ·   Drag to pan", UiStyle.VARIATION_DIM))
	legend.add_child(UiStyle.label("Right-click to set a waypoint. Click it again to clear.", UiStyle.VARIATION_DIM))
	for entry: Array in [["Personal waypoint", Compass.PIN_COLOR], ["Survey completed", WorldMap.SURVEYED], ["Escape pod (air)", Compass.POD_COLOR], ["Distress signal", PoiBuilder.DISTRESS_COLOR],
			["Your structures", WorldMap.STRUCTURE_COLOR], ["Death backpack", Compass.BACKPACK_COLOR],
			["Current objective", Compass.OBJECTIVE_COLOR]]:
		var l := UiStyle.label("■  " + str(entry[0]))
		l.add_theme_color_override(&"font_color", entry[1])
		legend.add_child(l)
	legend.add_child(UiStyle.label("Dark grid   ·   Uncharted", UiStyle.VARIATION_DIM))
	_coords = UiStyle.label("", UiStyle.VARIATION_DIM)
	legend.add_child(_coords)
	_minerals = OptionButton.new()
	_minerals.visible = false
	_minerals.item_selected.connect(_pin_mineral)
	legend.add_child(_minerals)


func _on_open(_data: Dictionary) -> void:
	_map.player_key = get_local_key()
	var list := ObjectiveList.load_default()
	var idx := list.current_index(world, _map.player_key) if world != null else list.objectives.size()
	_map.objective_poi = list.objectives[idx].poi if idx < list.objectives.size() else ""
	# While the pod directive chain runs, its step leads (same as the HUD compass).
	var directive := world.story.directives.get_current(_map.player_key) if world != null and world.story != null else null
	if directive != null:
		_map.objective_poi = DirectivePanel.destination(world, directive)
	var online := world != null and world.story != null and world.story.map_online(_map.player_key)
	_row.visible = online
	_offline.visible = not online
	if not online:
		_offline.text = "Survey link offline\n\n" + ("Missing terrain data   /   Wreck fabricator core" if world != null and world.story != null and world.story.compass_online(_map.player_key) else "Scanner required")
		return
	var local := world.get_local_player()
	if local != null and world.story.is_server():
		world.story.survey_position(_map.player_key, local.global_position)
	if not _map.is_baked():
		_map.bake()
		_center_here()
	_map.refresh_chart()
	_refresh_deposits()
	_coverage.text = "%.1f%% charted" % _map.coverage
	var p := world.get_local_player() if world != null else null
	if p != null:
		_coords.text = "You: %d, %d" % [roundi(p.global_position.x), roundi(p.global_position.z)]


func _center_here() -> void:
	var p := world.get_local_player()
	if p != null:
		_map.focus_on(p.global_position)
	else:
		_map.reset_view()


func get_map() -> WorldMap:
	return _map


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not _row.visible or _minerals.get_popup().visible:
		return
	_relay_time += delta
	if _relay_time >= 2.0:
		_refresh_deposits()
		_coverage.text = "%.1f%% charted" % _map.coverage


func _refresh_deposits() -> void:
	_relay_time = 0.0
	var p := world.get_local_player()
	if p == null or world.power == null:
		return
	var hits := {}
	var online := false
	for machine: Machine in world.power.get_machines():
		if machine is FieldStation and machine.powered and not (machine as FieldStation).medical:
			online = true
			var sites := (machine as FieldStation).deposits(get_local_key())
			for id: String in sites:
				if not hits.has(id) or p.global_position.distance_squared_to(sites[id]) < p.global_position.distance_squared_to(hits[id]):
					hits[id] = sites[id]
	_minerals.visible = online
	_map.deposits = hits
	_minerals.clear()
	_minerals.add_item("Ore relay   ·   Pin a deposit" if not hits.is_empty() else "Ore relay   ·   No returns")
	_minerals.disabled = hits.is_empty()
	var ids := hits.keys()
	ids.sort()
	for id: String in ids:
		var meters := roundi(p.global_position.distance_to(hits[id]))
		_minerals.add_item("%s    %d m" % [Content.get_resource_node(id).display_name, meters])
		_minerals.set_item_metadata(_minerals.item_count - 1, hits[id])


func _pin_mineral(index: int) -> void:
	if index < 1:
		return
	var pos: Vector3 = _minerals.get_item_metadata(index)
	_map.waypoint = pos
	_map.focus_on(pos)
	_map.waypoint_changed.emit(pos)
	_minerals.select(0)
