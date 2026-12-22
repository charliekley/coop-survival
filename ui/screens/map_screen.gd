class_name MapScreen
extends UiScreen
## World map (M): baked hill-shaded terrain with paths, POIs, structures, beacons, backpacks and
## players. The terrain is baked on first open (deterministic per seed, so every peer gets the same map).

var _map: WorldMap
var _pin: Label
var _clear: Button
var _coords: Label
var _row: HBoxContainer
var _offline: Label
var _coverage: Label
var _minerals: OptionButton
var _relay_time := 0.0
var _vehicles: VBoxContainer


func _init() -> void:
	screen_id = "map"
	title = "Survey chart"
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
	_map.chart_ready.connect(_on_chart_ready)
	_map.waypoint_changed.connect(_on_pin)
	legend.add_child(HSeparator.new())
	legend.add_child(UiStyle.label("ROUTE",UiStyle.VARIATION_DIM))
	_pin = UiStyle.label("")
	_pin.add_theme_color_override("font_color",Compass.PIN_COLOR)
	legend.add_child(_pin)
	var routes := HBoxContainer.new()
	legend.add_child(routes)
	var home := UiStyle.button("Pin pod")
	home.pressed.connect(_pin_home)
	routes.add_child(home)
	_clear = UiStyle.button("Clear pin")
	_clear.pressed.connect(_clear_pin)
	routes.add_child(_clear)
	_coords = UiStyle.label("",UiStyle.VARIATION_DIM)
	legend.add_child(_coords)
	_vehicles = VBoxContainer.new()
	legend.add_child(_vehicles)
	legend.add_child(HSeparator.new())
	for entry: Array in [["Survey completed",WorldMap.SURVEYED],["Escape pod",Compass.POD_COLOR],["Distress signal",PoiBuilder.DISTRESS_COLOR],["Your structures",WorldMap.STRUCTURE_COLOR],["Tagged by a drone",DroneOverlay.COLORS[DroneService.Tag.DEPOSIT]],["Death backpack",Compass.BACKPACK_COLOR],["Current objective",Compass.OBJECTIVE_COLOR]]:
		var l := UiStyle.label("■  " + str(entry[0]))
		l.add_theme_color_override(&"font_color",entry[1])
		legend.add_child(l)
	legend.add_child(UiStyle.label("Scroll to zoom   ·   Drag to pan",UiStyle.VARIATION_DIM))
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
	_map.queue_redraw()
	_refresh_deposits()
	_refresh_vehicles()
	_on_chart_ready(_map.coverage)
	_on_pin(_map.waypoint)


func _on_chart_ready(percent: float) -> void:
	_coverage.text = "%.1f%% charted" % percent


func _pin_home() -> void:
	_map.waypoint = world.environment.get_poi("pod")
	_map.waypoint_changed.emit(_map.waypoint)


func _clear_pin() -> void:
	_map.waypoint = Vector3.INF
	_map.waypoint_changed.emit(_map.waypoint)


static func bearing(offset: Vector3) -> int:
	return posmod(roundi(rad_to_deg(atan2(offset.x,-offset.z))),360)


func _on_pin(point: Vector3) -> void:
	var player := world.get_local_player()
	if player == null:
		return
	var pos := player.global_position
	_coords.text = "Position    %d, %d" % [roundi(pos.x),roundi(pos.z)]
	_clear.disabled = not point.is_finite()
	_pin.text = "Right-click to place a pin"
	if point.is_finite():
		var offset := point-pos
		var meters := Vector2(offset.x,offset.z).length()
		_pin.text = "%d m    /    %03d°" % [roundi(meters),bearing(offset)] if meters >= 1 else "At waypoint"
	_map.queue_redraw()


## One row per vehicle: where it is, a pin, and the call home. Rebuilt when the chart opens.
func _refresh_vehicles() -> void:
	UiStyle.clear_children(_vehicles)
	for v: Vehicle in world.power.vehicles.get_vehicles():
		var row := HBoxContainer.new()
		_vehicles.add_child(row)
		var name_label := UiStyle.label(v.tuning.display_name)
		name_label.add_theme_color_override(&"font_color", Compass.VEHICLE_COLOR)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var pin := UiStyle.button("Pin")
		pin.pressed.connect(_pin_vehicle.bind(v.entity_id))
		row.add_child(pin)
		var recall := UiStyle.button("Recall")
		recall.tooltip_text = "Drives itself back to where it was last docked. Costs %d%% of its battery" % roundi(world.power.vehicles.config.recall_cost * 100.0)
		recall.disabled = v.is_occupied() or v.has_standing()
		recall.pressed.connect(_recall_vehicle.bind(v.entity_id, recall))
		row.add_child(recall)
	_refresh_drones()


## A row for each drone lying somewhere or on its way; its owner can call it back.
func _refresh_drones() -> void:
	var service := world.power.drones
	for d: Drone in service.get_drones():
		var row := HBoxContainer.new()
		_vehicles.add_child(row)
		var name_label := UiStyle.label("%s  %d%%" % [service.config.display_name, roundi(d.charge * 100.0)])
		name_label.add_theme_color_override(&"font_color", Compass.VEHICLE_COLOR)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var pin := UiStyle.button("Pin")
		pin.pressed.connect(_pin_drone.bind(d.entity_id))
		row.add_child(pin)
		if d.owner_key == get_local_key():
			var recall := UiStyle.button("Recall")
			recall.tooltip_text = "Flies back to you. One that failed needs %d s on the ground first" % roundi(service.config.reboot_s)
			recall.disabled = d.in_air()
			recall.pressed.connect(service.request_recall.bind(d.entity_id))
			row.add_child(recall)


func _pin_drone(entity_id: int) -> void:
	var d := world.power.drones.get_drone(entity_id)
	if d != null:
		_map.waypoint = d.global_position
		_map.waypoint_changed.emit(_map.waypoint)


func _pin_vehicle(entity_id: int) -> void:
	var v := world.power.vehicles.get_vehicle(entity_id)
	if v != null:
		_map.waypoint = v.global_position
		_map.waypoint_changed.emit(_map.waypoint)


func _recall_vehicle(entity_id: int, button: Button) -> void:
	button.disabled = true
	world.power.vehicles.request_action(entity_id, VehicleService.ACTION_RECALL)


func _center_here() -> void:
	var p := world.get_local_player()
	if p != null:
		_map.focus_on(p.global_position)
	else:
		_map.reset_view()


func get_map() -> WorldMap:
	return _map


func _process(delta: float) -> void:
	if get_tree().paused or not is_visible_in_tree() or not _row.visible or _minerals.get_popup().visible:
		return
	_relay_time += delta
	if _relay_time >= 2.0:
		_refresh_deposits()
		_on_pin(_map.waypoint)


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
