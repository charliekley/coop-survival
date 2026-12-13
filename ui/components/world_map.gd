class_name WorldMap
extends Control
## Top-down map of the whole world: hill-shaded terrain baked once from the deterministic height
## function (no pre-made routes: trails only wear into the ground itself), named POIs, placed structures, beacons, backpacks and players (suit colours).
## Mouse wheel zooms around the cursor, left-drag pans. Pure presentation; reads the World while visible.

signal waypoint_changed(point: Vector3)

const RESOLUTION := 256
const BIOME_INKS: Array[Color] = [Color("276764"), Color("634978"), Color("a15c36"), Color("596584")]
const SURVEYED := Color("80ffbb")
const PIN_RADIUS := 13.0
const CONTOUR_STEP := 8.0
var waypoint := Vector3.INF
var deposits: Dictionary = {}
const MIN_SPAN := 80.0
const ZOOM_STEP := 1.25
const LABEL_FLIP_GAP := 14.0
const STRUCTURE_COLOR := Color(0.9, 0.92, 0.95)
const SHADE_STRENGTH := 0.9
const LIGHT_DIR := Vector2(-0.6, -0.8)
const POI_LABELS: Dictionary = {
	"crash_site": "Meridian wreck", "pod": "Escape pod", "grove": "Glow grove", "ore_field": "Ore field",
	"cave": "Crystal cave", "artifact": "Standing stones", "aft_section": "Aft section",
	"monolith": "Black monolith", "ruin_ring": "Stone ring", "fossil": "Giant bones",
	"geyser_field": "Crystal geysers", "glow_pool": "Glowing pool", "lost_pod": "Lost pod",
}
const FONT_SIZE := 13
const OBJECTIVE_RING := 9.0

var world: World
var player_key: String = ""
## POI of the current objective ("" = none): drawn with a gold ring.
var objective_poi: String = ""
var _tex: ImageTexture
var _terrain: Image
var _chart_revision := -1
var coverage := 0.0
var _font: Font
## Visible window: centre (world x, z) and width in meters.
var view_center: Vector2 = Vector2.ZERO
var view_span: float = 0.0
var _labels: Array[Rect2] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(520, 520)


func _ready() -> void:
	_font = get_theme_default_font()


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		refresh_chart()
		queue_redraw()


## Largest useful view: the playable area inside the raised rim.
func max_span() -> float:
	var env := world.environment
	return env.get_world_size() - env.config.rim_margin * 2.0


func reset_view() -> void:
	view_center = Vector2.ZERO
	view_span = max_span()


func focus_on(pos: Vector3) -> void:
	view_span = maxf(MIN_SPAN, max_span() * 0.36)
	view_center = Vector2(pos.x, pos.z)
	_clamp_view()
	queue_redraw()


## World x/z -> map pixel (north = -Z = up).
func world_to_map(pos: Vector3) -> Vector2:
	if view_span <= 0.0:
		reset_view()
	var origin := view_center - Vector2.ONE * view_span * 0.5
	return Vector2((pos.x - origin.x) / view_span * size.x, (pos.z - origin.y) / view_span * size.y)


func map_to_world(p: Vector2) -> Vector2:
	var origin := view_center - Vector2.ONE * view_span * 0.5
	return origin + p / size * view_span


## Zoom by `factor` (<1 = in) keeping the world point under `at` fixed.
func zoom(factor: float, at: Vector2) -> void:
	var before := map_to_world(at)
	view_span = clampf(view_span * factor, MIN_SPAN, max_span())
	view_center += before - map_to_world(at)
	_clamp_view()


func _clamp_view() -> void:
	var lim := (max_span() - view_span) * 0.5
	view_center = view_center.clamp(-Vector2.ONE * lim, Vector2.ONE * lim)


func _gui_input(event: InputEvent) -> void:
	if world == null:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			toggle_waypoint(mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(1.0 / ZOOM_STEP, mb.position)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(ZOOM_STEP, mb.position)
			accept_event()
	var mm := event as InputEventMouseMotion
	if mm != null and mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		view_center -= mm.relative / size * view_span
		_clamp_view()
		accept_event()


## Personal, per-session pin. Click close to a landmark to snap to its true position.
func toggle_waypoint(pixel: Vector2) -> void:
	if waypoint.is_finite() and pixel.distance_to(world_to_map(waypoint)) <= PIN_RADIUS:
		waypoint = Vector3.INF
	else:
		var ground := map_to_world(pixel)
		waypoint = Vector3(ground.x, 0.0, ground.y)
		var best := PIN_RADIUS
		for poi: String in world.environment.get_poi_names():
			var pos := world.environment.get_poi(poi)
			if not known(poi):
				continue
			var dist := world_to_map(pos).distance_to(pixel)
			if dist <= best:
				waypoint = pos
				best = dist
	waypoint_changed.emit(waypoint)
	queue_redraw()


## Resample the existing collision grid in native code. Each pixel also gets an ink colour
## from the already baked ground cover map. Headless sessions have no grass field.
func bake() -> void:
	if world == null or world.environment == null:
		return
	var env := world.environment
	var grid := env.get_height_grid()
	if grid.is_empty():
		return
	var n := TerrainBuilder.grid_size(env.config)
	var field := env.get_grass()
	var mask := field.mask if field != null else null
	var terrain := GrassMask.height_image(grid, n)
	terrain.resize(RESOLUTION, RESOLUTION, Image.INTERPOLATE_BILINEAR)
	var heights := terrain.get_data().to_float32_array()
	var step := env.get_world_size() / float(RESOLUTION)
	var half := env.get_world_size() * 0.5
	var img := Image.create(RESOLUTION, RESOLUTION, false, Image.FORMAT_RGB8)
	var light := LIGHT_DIR.normalized()
	for j in RESOLUTION:
		var z := (j + 0.5) * step - half
		for i in RESOLUTION:
			var k := j * RESOLUTION + i
			var h := heights[k]
			var hx := heights[k + mini(1, RESOLUTION - i - 1)] - heights[k - mini(i, 1)]
			var hz := heights[k + mini(1, RESOLUTION - j - 1) * RESOLUTION] - heights[k - mini(j, 1) * RESOLUTION]
			var slope := Vector2(hx, hz) / (2.0 * step)
			var shade := clampf(1.0 + slope.dot(light) * SHADE_STRENGTH, 0.55, 1.35)
			var x := (i + 0.5) * step - half
			var w := mask.biome_weights_at(x, z) if mask != null else env.get_biome_weights(x, z)
			var ink := BIOME_INKS[0] * w.x + BIOME_INKS[1] * w.y + BIOME_INKS[2] * w.z + BIOME_INKS[3] * w.w
			var contour := absf(h - roundf(h / CONTOUR_STEP) * CONTOUR_STEP)
			var line := 1.0 - smoothstep(0.0, clampf(slope.length() * step, 0.1, 1.4), contour)
			img.set_pixel(i, j, ink * (shade - line * 0.18) + Color.WHITE * smoothstep(0.0, 36.0, h) * 0.18)
	_terrain = img
	_chart_revision = -1
	refresh_chart()


func known(poi: String) -> bool:
	return poi == "pod" or world.story.explored(player_key, world.environment.get_poi(poi)) or world.story.has_log(player_key, "survey_" + poi)


func refresh_chart() -> void:
	if _terrain == null or world.story == null or _chart_revision == world.story.chart_revision:
		return
	_chart_revision = world.story.chart_revision
	var n := StoryService.CHART_SIZE
	var cells := world.story.chart(player_key)
	var mask := Image.create_from_data(n, n, false, Image.FORMAT_L8, cells)
	mask.resize(RESOLUTION, RESOLUTION, Image.INTERPOLATE_BILINEAR)
	var ink := mask.get_data()
	var img := _terrain.duplicate() as Image
	var seen := 0
	var total := 0
	var border := roundi(world.environment.config.rim_margin / world.environment.get_world_size() * RESOLUTION)
	for y in RESOLUTION:
		for x in RESOLUTION:
			var a := ink[y * RESOLUTION + x]
			if x >= border and y >= border and x < RESOLUTION - border and y < RESOLUTION - border:
				total += 1
				seen += int(a >= 128)
			if a < 255:
				var grid := Color("1b3343") if x % 16 == 0 or y % 16 == 0 else Color("0c1b29")
				img.set_pixel(x, y, grid if a == 0 else grid.lerp(img.get_pixel(x,y), a / 255.0))
	coverage = seen * 100.0 / maxi(1, total)
	if _tex == null:
		_tex = ImageTexture.create_from_image(img)
	else:
		_tex.update(img)
	queue_redraw()


func is_baked() -> bool:
	return _tex != null


func _draw() -> void:
	if world == null or world.environment == null:
		return
	var env := world.environment
	_labels.clear()
	if view_span <= 0.0:
		reset_view()
	if _tex != null:
		var full := env.get_world_size()
		var px := float(RESOLUTION) / full
		var origin := view_center - Vector2.ONE * view_span * 0.5 + Vector2.ONE * full * 0.5
		draw_texture_rect_region(_tex, Rect2(Vector2.ZERO, size), Rect2(origin * px, Vector2.ONE * view_span * px))
	for key: String in deposits:
		var dot := world_to_map(deposits[key])
		draw_circle(dot, 6.0, Color("081822"))
		_diamond(dot, Color("ffbd62"), 4.5)
	if waypoint.is_finite():
		var pin := world_to_map(waypoint)
		var player := world.get_local_player()
		if player != null:
			draw_dashed_line(world_to_map(player.global_position), pin, Compass.PIN_COLOR, 1.5, 5.0)
		draw_arc(pin, PIN_RADIUS, 0, TAU, 32, Compass.PIN_COLOR, 2.5, true)
		_diamond(pin, Compass.PIN_COLOR, 7)
	if world.building != null:
		for id: int in world.building.get_pieces():
			var p := world_to_map(world.building.get_piece_transform(id).origin)
			draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), STRUCTURE_COLOR)
		for b: Dictionary in world.building.get_pieces_of(world.building.config.beacon_piece_id):
			_diamond(world_to_map(b["pos"]), _color_of(str(b["owner"])), 6.0)
	var names := env.get_poi_names()
	var sites := env.get_landmarks()
	for poi: String in POI_LABELS:
		if names.has(poi) and known(poi):
			var p := world_to_map(env.get_poi(poi))
			var color := Compass.POD_COLOR if poi == "pod" else (PoiBuilder.DISTRESS_COLOR if poi == "aft_section" else UiStyle.COLOR_TEXT)
			if sites.has(poi) and world.story != null:
				var scanned := world.story.has_log(player_key, "survey_" + poi)
				if scanned:
					color = SURVEYED
					draw_circle(p, 7.0, Color("0b2832"))
					draw_polyline(PackedVector2Array([p + Vector2(-4, 0), p + Vector2(-1, 3), p + Vector2(4, -3)]), color, 2.0, true)
				else:
					_diamond(p, Color("142431"), 7)
					_diamond(p, color, 5)
			else:
				draw_circle(p, 4.0, color)
			if poi == objective_poi:
				color = Compass.OBJECTIVE_COLOR
				draw_arc(p, OBJECTIVE_RING, 0.0, TAU, 24, color, 2.0)
			_label(str(POI_LABELS[poi]), p + Vector2(7, 4), color)
	if world.survival != null:
		for pos: Vector3 in world.survival.get_backpack_positions():
			_diamond(world_to_map(pos), Compass.BACKPACK_COLOR, 5.0)
		var cot := world.survival.get_local_respawn_cot_pos()
		if cot != Vector3.INF:
			_diamond(world_to_map(cot), Compass.COT_COLOR, 5.0)
			_label("Your cot", world_to_map(cot) + Vector2(7, 4), Compass.COT_COLOR)
	if world.players != null:
		for pl: Player in world.players.get_all_players():
			if is_instance_valid(pl):
				_arrow(world_to_map(pl.global_position), pl.rotation.y, _color_of(pl.player_key), pl.player_key == player_key)
				_label(pl.display_name, world_to_map(pl.global_position) + Vector2(9, -6), _color_of(pl.player_key))


func _diamond(p: Vector2, color: Color, r: float) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), color)


## Arrow pointing where the player looks (yaw 0 = north/up).
func _arrow(p: Vector2, yaw: float, color: Color, local: bool) -> void:
	var r := 9.0 if local else 7.0
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var side := Vector2(-fwd.y, fwd.x)
	var pts := PackedVector2Array([p + fwd * r, p - fwd * r * 0.6 + side * r * 0.6, p - fwd * r * 0.25, p - fwd * r * 0.6 - side * r * 0.6])
	if local:
		draw_circle(p, r + 3.0, Color(1, 1, 1, 0.35))
	draw_colored_polygon(pts, color)


## Draws a label, moving it down past any label it would overlap.
func _label(t: String, at: Vector2, color: Color) -> void:
	if _font == null or not Rect2(Vector2.ZERO, size).grow(LABEL_FLIP_GAP).has_point(at):
		return
	var sz := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var rect := Rect2(at - Vector2(0, sz.y * 0.75), sz)
	if rect.end.x > size.x:
		rect.position.x = maxf(0.0, at.x - sz.x - LABEL_FLIP_GAP)
	var moved := true
	while moved:
		moved = false
		for r: Rect2 in _labels:
			if r.intersects(rect):
				rect.position.y = r.end.y + 1.0
				moved = true
	_labels.append(rect)
	at = Vector2(rect.position.x, rect.position.y + sz.y * 0.75)
	draw_string_outline(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 3, Color(0, 0, 0, 0.7))
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


## A player's chosen suit colour (a stable per-key colour without a player service).
func _color_of(player_key: String) -> Color:
	return world.players.color_of(player_key) if world != null and world.players != null \
		else AstronautModel.color_for_key(player_key)
