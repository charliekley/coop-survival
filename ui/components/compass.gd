class_name Compass
extends Control
## Top-of-screen compass strip: cardinal letters, the escape pod, the aft section's distress signal,
## the current objective's POI (gold),
## beacons, backpacks, your respawn cot and every other player (in their suit colour, with distance). Pure presentation; reads positions from the World each frame.

const PIN_COLOR := Color("ff91ce")
const WIDTH := 560.0
const HEIGHT := 56.0
## Marker labels go on the first free of these rows (skipped if both overlap).
const LABEL_ROWS: Array[float] = [34.0, 48.0]
const MARKER_Y := 24.0
const LABEL_GAP := 6.0
## Degrees of view shown across the strip.
const SPAN_DEG := 160.0
const TICK_STEP_DEG := 15.0
const CARDINALS: Dictionary = {0.0: "N", -90.0: "E", 180.0: "S", 90.0: "W"}
const POD_COLOR := Color(0.35, 0.95, 1.0)
const BG := Color(0.04, 0.07, 0.1, 0.55)
const BACKPACK_COLOR := Color(1.0, 0.6, 0.2)
const OBJECTIVE_COLOR := Color(1.0, 0.88, 0.35)
const VEHICLE_COLOR := Color(1.0, 0.66, 0.42)
## What a recon drone tagged: only the nearest few, or the strip drowns in labels.
const TAGS_SHOWN := 4
const TAG_RANGE := 120.0
const COT_COLOR := Color(0.55, 0.75, 1.0)
## Fixed world POIs always on the compass: poi name -> [label, colour].
const POI_MARKERS: Dictionary = {
	"pod": ["Pod", POD_COLOR],
	"aft_section": ["Distress signal", PoiBuilder.DISTRESS_COLOR],
	"lost_pod": ["Beacon", PoiBuilder.DISTRESS_COLOR],
}

var waypoint := Vector3.INF
var world: World
var player: Player
## Set by the HUD from the current objective: a POI name to point at ("" = none) and its label.
var objective_poi: String = ""
## The exact thing to reach at `objective_poi` (INF = the middle of the place).
var objective_at: Vector3 = Vector3.INF
var objective_label: String = ""
var _font: Font
var _pending: Array[Dictionary] = []


func set_waypoint(point: Vector3) -> void:
	waypoint = point
	queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_font = get_theme_default_font()


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


## Signed angle (radians) of `to` relative to where a viewer at `from` with heading `yaw` looks.
## 0 = straight ahead, positive = to the left (Godot's yaw grows counter-clockwise from above).
static func relative_bearing(yaw: float, from: Vector3, to: Vector3) -> float:
	var d := to - from
	var heading := atan2(-d.x, -d.z)
	return wrapf(heading - yaw, -PI, PI)


## Strip x position for a relative bearing, or NAN when it's outside the visible span.
static func bearing_to_x(rel: float, width: float = WIDTH) -> float:
	var half := deg_to_rad(SPAN_DEG) * 0.5
	if absf(rel) > half:
		return NAN
	return width * 0.5 - rel / half * width * 0.5


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if player == null or not is_instance_valid(player) or world == null:
		return
	var yaw := player.view_yaw()
	var w := size.x
	var deg := -180.0
	while deg < 180.0:
		var rel := wrapf(deg_to_rad(deg) - yaw, -PI, PI)
		var x := bearing_to_x(rel, w)
		if not is_nan(x):
			if deg == -180.0 or CARDINALS.has(deg):
				_text("S" if deg == -180.0 else CARDINALS[deg], Vector2(x, 15), UiStyle.COLOR_TEXT, 16)
			else:
				draw_line(Vector2(x, 4), Vector2(x, 10), UiStyle.COLOR_DIM, 1.0)
		deg += TICK_STEP_DEG
	draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, 6), UiStyle.COLOR_TEAL, 2.0)
	var here := player.view_position()
	_pending.clear()
	if world.environment != null:
		var names := world.environment.get_poi_names()
		for poi: String in POI_MARKERS:
			if poi != "pod" and poi != objective_poi and world.story != null and not world.story.explored(player.player_key, world.environment.get_poi(poi)):
				continue
			if names.has(poi):
				var m: Array = POI_MARKERS[poi]
				var at := objective_at if poi == objective_poi and objective_at != Vector3.INF else world.environment.get_poi(poi)
				_marker(at, str(m[0]), m[1], yaw, here, w)
		if objective_poi != "" and not POI_MARKERS.has(objective_poi) and names.has(objective_poi):
			_marker(world.environment.get_poi(objective_poi), objective_label, OBJECTIVE_COLOR, yaw, here, w)
	if world.building != null:
		for b: Dictionary in world.building.get_pieces_of(world.building.config.beacon_piece_id):
			_marker(b["pos"], "Beacon", _color_of(str(b["owner"])), yaw, here, w)
	if world.building != null:
		for b: Dictionary in world.building.get_pieces_of(FieldShelter.PIECE_ID):
			_marker(b["pos"], "Field shelter", _color_of(str(b["owner"])), yaw, here, w)
	if world.power != null:
		var riding := world.power.vehicles.get_local_vehicle()
		for v: Vehicle in world.power.vehicles.get_vehicles():
			if v != riding:
				_marker(v.global_position, v.tuning.display_name, VEHICLE_COLOR, yaw, here, w)
		_draw_drones(yaw, here, w)
	if world.survival != null:
		for pos: Vector3 in world.survival.get_backpack_positions():
			_marker(pos, "Backpack", BACKPACK_COLOR, yaw, here, w)
		var cot := world.survival.get_local_respawn_cot_pos()
		if cot != Vector3.INF:
			_marker(cot, "Your cot", COT_COLOR, yaw, here, w)
	if world.players != null:
		for pg: Dictionary in world.players.get_active_pings():
			var who := world.players.get_player_by_key(str(pg["key"]))
			var nm := who.display_name if who != null else "Ping"
			_marker(pg["pos"], "%s ping" % nm, _color_of(str(pg["key"])), yaw, here, w)
		for p: Player in world.players.get_all_players():
			if p != player and is_instance_valid(p):
				_marker(p.global_position, p.display_name, _color_of(p.player_key), yaw, here, w)
	if waypoint.is_finite():
		var bearing := relative_bearing(yaw, here, waypoint)
		var x := bearing_to_x(bearing, w)
		var distance := Vector2(waypoint.x - here.x, waypoint.z - here.z).length()
		if is_nan(x):
			x = 9.0 if bearing > 0.0 else w - 9.0
		var text := "%s%d m" % [("‹ " if bearing > 0.0 else "› ") if absf(rad_to_deg(bearing)) > SPAN_DEG * 0.5 else "", roundi(distance)]
		# Reserve a place below the strip's usual marker labels even in a crowded base.
		var center := Vector2(x, MARKER_Y)
		draw_circle(center, 7, Color("0f1924"))
		draw_arc(center, 6.0, 0, TAU, 18, PIN_COLOR, 2.0, true)
		draw_circle(center, 2, PIN_COLOR)
		var tag := Vector2(clampf(x, 36.0, w - 36.0), HEIGHT + 13)
		draw_rect(Rect2(tag - Vector2(34, 13), Vector2(68, 18)), Color("101e2bee"))
		_text(text, tag, PIN_COLOR, 13)
	_draw_labels()


## Drones out in the world, the pilot's own body while flying one, and the nearest things a drone tagged.
func _draw_drones(yaw: float, here: Vector3, w: float) -> void:
	var service := world.power.drones
	for d: Drone in service.get_drones():
		if d != player.drone:
			_marker(d.global_position, service.config.display_name, VEHICLE_COLOR, yaw, here, w)
	if player.is_remote():
		_marker(player.global_position, "You", _color_of(player.player_key), yaw, here, w)
	for t: Dictionary in service.nearest_tags(here, TAGS_SHOWN, TAG_RANGE):
		_marker(t["pos"], service.tag_label(t), DroneOverlay.COLORS[int(t["kind"])], yaw, here, w)


func _marker(pos: Vector3, label: String, color: Color, yaw: float, here: Vector3, w: float) -> void:
	var x := bearing_to_x(relative_bearing(yaw, here, pos), w)
	if is_nan(x):
		return
	var y := MARKER_Y
	var pts := PackedVector2Array([Vector2(x, y - 6), Vector2(x + 5, y), Vector2(x, y + 6), Vector2(x - 5, y)])
	draw_colored_polygon(pts, color)
	var dist := Vector2(pos.x - here.x, pos.z - here.z).length()
	_pending.append({"x": x, "text": "%s %dm" % [label, roundi(dist)], "color": color})


## Labels centred under their markers, sorted left to right; a label that would overlap the previous
## one in a row drops to the next row.
func _draw_labels() -> void:
	if _font == null:
		return
	_pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["x"]) < float(b["x"]))
	var row_end: Array[float] = []
	for r in LABEL_ROWS.size():
		row_end.append(-INF)
	for m: Dictionary in _pending:
		var t := str(m["text"])
		var tw := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var left := clampf(float(m["x"]) - tw * 0.5, 0.0, size.x - tw)
		for r in LABEL_ROWS.size():
			if left >= row_end[r] + LABEL_GAP:
				draw_string(_font, Vector2(left, LABEL_ROWS[r] + 5.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, m["color"])
				row_end[r] = left + tw
				break


func _text(t: String, at: Vector2, color: Color, font_size: int, centered: bool = true) -> void:
	if _font == null:
		return
	var tw := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var p := at - Vector2(tw * 0.5, 0) if centered else at
	draw_string(_font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## A player's chosen suit colour (a stable per-key colour without a player service).
func _color_of(player_key: String) -> Color:
	return world.players.color_of(player_key) if world != null and world.players != null \
		else AstronautModel.color_for_key(player_key)
