class_name WorldMap
extends Control
## Top-down map of the whole world: hill-shaded terrain baked once from the deterministic height
## function (no pre-made routes: trails only wear into the ground itself), named POIs, placed structures, beacons, backpacks and players (suit colours).
## Mouse wheel zooms around the cursor, left-drag pans. Pure presentation; reads the World while visible.

const RESOLUTION := 256
const MIN_SPAN := 80.0
const ZOOM_STEP := 1.25
const LABEL_FLIP_GAP := 14.0
const LOW := Color(0.08, 0.27, 0.3)
const HIGH := Color(0.62, 0.45, 0.33)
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
		queue_redraw()


## Largest useful view: the playable area inside the raised rim.
func max_span() -> float:
	var env := world.environment
	return env.get_world_size() - env.config.rim_margin * 2.0


func reset_view() -> void:
	view_center = Vector2.ZERO
	view_span = max_span()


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
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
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


## Bakes the terrain texture (once per world; ~25k height samples).
func bake() -> void:
	if world == null or world.environment == null:
		return
	var env := world.environment
	var half := env.get_world_size() * 0.5
	var step := env.get_world_size() / float(RESOLUTION)
	var heights := PackedFloat32Array()
	heights.resize(RESOLUTION * RESOLUTION)
	var lo := INF
	var hi := -INF
	var playable := half - env.config.rim_margin
	for j in RESOLUTION:
		for i in RESOLUTION:
			var h := env.get_height(-half + (i + 0.5) * step, -half + (j + 0.5) * step)
			heights[j * RESOLUTION + i] = h
			if absf(-half + (i + 0.5) * step) < playable and absf(-half + (j + 0.5) * step) < playable:
				lo = minf(lo, h)
				hi = maxf(hi, h)
	var img := Image.create(RESOLUTION, RESOLUTION, false, Image.FORMAT_RGB8)
	var light := LIGHT_DIR.normalized()
	for j in RESOLUTION:
		for i in RESOLUTION:
			var h := heights[j * RESOLUTION + i]
			var hx := heights[j * RESOLUTION + mini(i + 1, RESOLUTION - 1)] - heights[j * RESOLUTION + maxi(i - 1, 0)]
			var hz := heights[mini(j + 1, RESOLUTION - 1) * RESOLUTION + i] - heights[maxi(j - 1, 0) * RESOLUTION + i]
			var slope := Vector2(hx, hz) / (2.0 * step)
			var shade := clampf(1.0 + slope.dot(light) * SHADE_STRENGTH, 0.55, 1.35)
			var c := LOW.lerp(HIGH, clampf((h - lo) / maxf(hi - lo, 0.001), 0.0, 1.0))
			img.set_pixel(i, j, Color(c.r * shade, c.g * shade, c.b * shade))
	_tex = ImageTexture.create_from_image(img)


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
	if world.building != null:
		for id: int in world.building.get_pieces():
			var p := world_to_map(world.building.get_piece_transform(id).origin)
			draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), STRUCTURE_COLOR)
		for b: Dictionary in world.building.get_pieces_of(world.building.config.beacon_piece_id):
			_diamond(world_to_map(b["pos"]), _color_of(str(b["owner"])), 6.0)
	for poi: String in POI_LABELS:
		if env.get_poi_names().has(poi):
			var p := world_to_map(env.get_poi(poi))
			var color := Compass.POD_COLOR if poi == "pod" else (PoiBuilder.DISTRESS_COLOR if poi == "aft_section" else UiStyle.COLOR_TEXT)
			if poi == objective_poi:
				color = Compass.OBJECTIVE_COLOR
				draw_arc(p, OBJECTIVE_RING, 0.0, TAU, 24, color, 2.0)
			draw_circle(p, 4.0, color)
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
	if _font == null:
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
