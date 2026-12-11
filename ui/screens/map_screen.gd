class_name MapScreen
extends UiScreen
## World map (M): baked hill-shaded terrain with paths, POIs, structures, beacons, backpacks and
## players. The terrain is baked on first open (deterministic per seed, so every peer gets the same map).

var _map: WorldMap
var _coords: Label


func _init() -> void:
	screen_id = "map"
	title = "Map"
	super._init()


func _build_body(body: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(row)
	_map = WorldMap.new()
	_map.world = world
	row.add_child(_map)
	var legend := VBoxContainer.new()
	legend.custom_minimum_size.x = 260
	row.add_child(legend)
	legend.add_child(UiStyle.label("North is up. Wheel: zoom   Drag: pan", UiStyle.VARIATION_DIM))
	for entry: Array in [["Escape pod (air)", Compass.POD_COLOR], ["Distress signal", PoiBuilder.DISTRESS_COLOR],
			["Your structures", WorldMap.STRUCTURE_COLOR], ["Death backpack", Compass.BACKPACK_COLOR],
			["Current objective", Compass.OBJECTIVE_COLOR]]:
		var l := UiStyle.label("■  " + str(entry[0]))
		l.add_theme_color_override(&"font_color", entry[1])
		legend.add_child(l)
	legend.add_child(UiStyle.label("Players and beacons use each player's suit colour.", UiStyle.VARIATION_DIM))
	_coords = UiStyle.label("", UiStyle.VARIATION_DIM)
	legend.add_child(_coords)


func _on_open(_data: Dictionary) -> void:
	_map.player_key = get_local_key()
	var list := ObjectiveList.load_default()
	var idx := list.current_index(world, _map.player_key) if world != null else list.objectives.size()
	_map.objective_poi = list.objectives[idx].poi if idx < list.objectives.size() else ""
	# While the pod directive chain runs, its step leads (same as the HUD compass).
	var directive := world.story.directives.get_current(_map.player_key) if world != null and world.story != null else null
	if directive != null:
		_map.objective_poi = directive.poi
	if not _map.is_baked():
		_map.bake()
		_map.reset_view()
	var p := world.get_local_player() if world != null else null
	if p != null:
		_coords.text = "You: %d, %d" % [roundi(p.global_position.x), roundi(p.global_position.z)]


func get_map() -> WorldMap:
	return _map
