class_name WorldMap
extends Control
## Top-down map of the whole world: hill-shaded terrain baked once from the deterministic height
## function (no pre-made routes: trails only wear into the ground itself), named POIs, placed structures, beacons, backpacks and players (suit colours).
## Mouse wheel zooms around the cursor, left-drag pans. Pure presentation; reads the World while visible.

signal chart_ready(percent: float)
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
## Part of a marker's box that names must not cover (its corners are empty).
const MARK_SHARE := 0.7
## A name pushed further than this from its place gets a line back to it.
const LEADER_FROM := 12.0
const STRUCTURE_COLOR := Color(0.9, 0.92, 0.95)
## Places the story opened (StoryService.get_markers).
const STORY_COLOR := Color("ffcf8f")
const SHADE_STRENGTH := 0.9
const LIGHT_DIR := Vector2(-0.6, -0.8)
const POI_LABELS: Dictionary = {
	"crash_site": "Meridian wreck", "pod": "Escape pod", "grove": "Glow grove", "ore_field": "Ore field",
	"cave": "Crystal cave", "artifact": "Standing stones", "aft_section": "Aft section",
	"monolith": "Black monolith", "ruin_ring": "Stone ring", "fossil": "Giant bones",
	"geyser_field": "Crystal geysers", "glow_pool": "Glowing pool", "lost_pod": "Lost pod",
}
const FONT_SIZE := 13
## Widest view (m) that still names each drone tag.
const TAG_NAME_SPAN := 420.0
const OBJECTIVE_RING := 9.0

var world: World
var player_key: String = ""
## POI of the current objective ("" = none): drawn with a gold ring.
var objective_poi: String = ""
var _tex: ImageTexture
const SLICE_USEC := 1700
const UNKNOWN := Color("0b1b29")
var _terrain: Image
var _blank := PackedByteArray()
var _heights := PackedFloat32Array()
var _ink := PackedByteArray()
var _painted := PackedByteArray()
var _cursor := 0
var _origin_row := 0
var _queued_ink := PackedByteArray()
var _border := 0
var _step := 0.0
var _half := 0.0
var _mask: GrassMask
var _dirty := false
var _last_upload := 0
var painted_pixels := 0
var longest_slice_usec := 0
var _chart_revision := -1
var coverage := 0.0
var _font: Font
## Visible window: centre (world x, z) and width in meters.
var view_center: Vector2 = Vector2.ZERO
var view_span: float = 0.0
var _labels: Array[Rect2] = []
## Markers drawn so far (kept clear of names) and the names waiting to be drawn over them.
var _marks: Array[Rect2] = []
var _waiting: Array[Dictionary] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(520, 520)


func _ready() -> void:
	_font = get_theme_default_font()


## Solo stops simulation while reading. Only live maps need periodic marker updates.
const LIVE_MARKER_PERIOD := 0.1
var _marker_time := 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree() or world == null:
		return
	refresh_chart()
	if is_painting():
		_paint_slice()
	if get_tree().paused:
		return
	_marker_time += delta
	if _marker_time >= LIVE_MARKER_PERIOD:
		_marker_time = 0.0
		queue_redraw()


## Largest useful view: the playable area inside the raised rim.
func max_span() -> float:
	var env := world.environment
	return env.get_world_size() - env.config.rim_margin * 2.0


func reset_view() -> void:
	view_center = Vector2.ZERO
	view_span = max_span()
	queue_redraw()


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
	queue_redraw()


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
	_mask = field.mask if field != null else null
	var terrain := GrassMask.height_image(grid, n)
	terrain.resize(RESOLUTION, RESOLUTION, Image.INTERPOLATE_BILINEAR)
	_heights = terrain.get_data().to_float32_array()
	_step = env.get_world_size() / float(RESOLUTION)
	_half = env.get_world_size() * 0.5
	_border = roundi(env.config.rim_margin / _step)
	_terrain = Image.create(RESOLUTION, RESOLUTION, false, Image.FORMAT_RGB8)
	_terrain.fill(UNKNOWN)
	_tex = ImageTexture.create_from_image(_terrain)
	_blank.resize(64)
	_painted.resize(RESOLUTION * RESOLUTION)
	_painted.fill(0)
	_chart_revision = -1
	refresh_chart()


func is_painting() -> bool:
	return _cursor < _ink.size()


## Paint nearby rows first. Only changed survey pixels pay for biome and contour sampling.
## The screen runs while solo is paused. Closing it suspends this work without a thread.
func _paint_slice() -> void:
	var start := Time.get_ticks_usec()
	var changed := false
	while is_painting():
		var row := _cursor / RESOLUTION
		var j := posmod(_origin_row + (row+1)/2 * (1 if row%2 else -1),RESOLUTION)
		var col := _cursor % RESOLUTION
		var first := j*RESOLUTION+col
		if _ink.slice(first,first+64) == _blank and _painted.slice(first,first+64) == _blank:
			_cursor += 64
			if Time.get_ticks_usec()-start >= SLICE_USEC:
				break
			continue
		for i in range(col,col+64):
			var k := j*RESOLUTION+i
			var alpha := _ink[k]
			if _painted[k] == alpha:
				continue
			_painted[k] = alpha
			changed = true
			if alpha == 0:
				_terrain.set_pixel(i,j,UNKNOWN)
				continue
			painted_pixels += 1
			var h := _heights[k]
			var hx := _heights[k + mini(1, RESOLUTION-i-1)] - _heights[k-mini(i,1)]
			var hz := _heights[k + mini(1, RESOLUTION-j-1)*RESOLUTION] - _heights[k-mini(j,1)*RESOLUTION]
			var slope := Vector2(hx,hz)/(2.0*_step)
			var shade := clampf(1.0 + slope.dot(LIGHT_DIR)*SHADE_STRENGTH,0.55,1.35)
			var x := (i+.5)*_step-_half
			var z := (j+.5)*_step-_half
			var w := _mask.biome_weights_at(x,z) if _mask != null else world.environment.get_biome_weights(x,z)
			var ink := BIOME_INKS[0]*w.x + BIOME_INKS[1]*w.y + BIOME_INKS[2]*w.z + BIOME_INKS[3]*w.w
			var contour := absf(h - roundf(h/CONTOUR_STEP)*CONTOUR_STEP)
			var line := 1.0-smoothstep(0.0,clampf(slope.length()*_step,.18,1.4),contour)
			var color := ink*(shade-line*.28) + Color.WHITE*smoothstep(0.0,36.0,h)*.18
			_terrain.set_pixel(i,j,UNKNOWN.lerp(color,alpha/255.0))
		_cursor += 64
		if Time.get_ticks_usec()-start >= SLICE_USEC:
			break
	_dirty = _dirty or changed
	if _dirty and (not is_painting() or Time.get_ticks_msec()-_last_upload > 32):
		_tex.update(_terrain)
		_last_upload = Time.get_ticks_msec()
		_dirty = false
		queue_redraw()
	if not is_painting() and not _queued_ink.is_empty():
		_ink = _queued_ink
		_queued_ink = PackedByteArray()
		_cursor = 0
	longest_slice_usec = maxi(longest_slice_usec,Time.get_ticks_usec()-start)


func known(poi: String) -> bool:
	return poi == "pod" or world.story.explored(player_key, world.environment.get_poi(poi)) or world.story.has_log(player_key, "survey_" + poi)


func refresh_chart() -> void:
	if _terrain == null or world.story == null or _chart_revision == world.story.chart_revision:
		return
	_chart_revision = world.story.chart_revision
	var n := StoryService.CHART_SIZE
	var mask := Image.create_from_data(n,n,false,Image.FORMAT_L8,world.story.chart(player_key))
	# Count charted ground immediately, independent of incremental rendering.
	# At 2x, the nearest binary cell contributes at least 9/16 of bilinear weight.
	var visited := mask.duplicate() as Image
	visited.resize(RESOLUTION,RESOLUTION,Image.INTERPOLATE_NEAREST)
	var side := RESOLUTION-2*_border
	coverage = visited.get_region(Rect2i(_border,_border,side,side)).get_data().count(255)*100.0/maxi(1,side*side)
	chart_ready.emit(coverage)
	mask.resize(RESOLUTION,RESOLUTION,Image.INTERPOLATE_BILINEAR)
	# Keep only the latest pending revision so far rows cannot starve on live maps.
	if is_painting():
		_queued_ink = mask.get_data()
		return
	_ink = mask.get_data()
	_cursor = 0
	var local := world.get_local_player()
	_origin_row = int((local.global_position.z+_half)/_step) if local != null else RESOLUTION/2


func _graticule() -> void:
	var meters := 25.0 if view_span < 240 else (50.0 if view_span < 500 else 100.0)
	var gap := size.x * meters/view_span
	var origin := world_to_map(Vector3.ZERO)
	var lines := Color(.53,.81,.88,.17)
	var x := fposmod(origin.x,gap)
	while x < size.x:
		draw_line(Vector2(x,0),Vector2(x,size.y),lines)
		x += gap
	var y := fposmod(origin.y,gap)
	while y < size.y:
		draw_line(Vector2(0,y),Vector2(size.x,y),lines)
		y += gap
	var corner := Vector2(16,size.y-16)
	draw_rect(Rect2(corner-Vector2(8,29),Vector2(gap+16,37)),Color("091522db"))
	draw_string(_font,corner-Vector2(0,9),"%d m" % int(meters),HORIZONTAL_ALIGNMENT_LEFT,-1,13)
	draw_line(corner,corner+Vector2(gap,0),Color.WHITE,2)
	for end: float in [0.0,gap]:
		draw_line(corner+Vector2(end,0),corner+Vector2(end,-5),Color.WHITE,2)
	draw_circle(Vector2(27,30),21,Color("091522db"))
	draw_string(_font,Vector2(22,43),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,13)
	draw_colored_polygon(PackedVector2Array([Vector2(27,12),Vector2(34,29),Vector2(27,25),Vector2(20,29)]),UiStyle.COLOR_TEAL)


func is_baked() -> bool:
	return _tex != null


func _draw() -> void:
	if world == null or world.environment == null:
		return
	var env := world.environment
	_labels.clear()
	_marks.clear()
	_waiting.clear()
	if view_span <= 0.0:
		reset_view()
	if _tex != null:
		var full := env.get_world_size()
		var px := float(RESOLUTION) / full
		var origin := view_center - Vector2.ONE * view_span * 0.5 + Vector2.ONE * full * 0.5
		draw_texture_rect_region(_tex, Rect2(Vector2.ZERO, size), Rect2(origin * px, Vector2.ONE * view_span * px))
		_graticule()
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
		for b: Dictionary in world.building.get_pieces_of(FieldShelter.PIECE_ID):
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
				_mark(p, 4.0)
			if poi == objective_poi:
				color = Compass.OBJECTIVE_COLOR
				draw_arc(p, OBJECTIVE_RING, 0.0, TAU, 24, color, 2.0)
			_label(str(POI_LABELS[poi]), p + Vector2(7, 4), color)
	if world.story != null:
		for m: Array in world.story.get_markers():
			var p := world_to_map(m[1])
			_diamond(p, STORY_COLOR, 6.0)
			_label(str(m[0]), p + Vector2(8, 4), STORY_COLOR)
	if world.power != null:
		for v: Vehicle in world.power.vehicles.get_vehicles():
			var at := world_to_map(v.global_position)
			_diamond(at, Color("081822"), 8.0)
			_diamond(at, Compass.VEHICLE_COLOR, 6.0)
			if not v.is_occupied():
				_label(v.tuning.display_name, at + Vector2(9, 4), Compass.VEHICLE_COLOR)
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
	if world.power != null:
		_draw_drones()
	for entry: Dictionary in _waiting:
		_place_label(entry["text"], entry["at"], entry["color"], entry["may_move"])


## Recon drones and what they tagged, after everything else: a tag's name is left out where it has no room.
func _draw_drones() -> void:
	var service := world.power.drones
	for d: Drone in service.get_drones():
		var at := world_to_map(d.global_position)
		_diamond(at, Color("081822"), 7.0)
		_diamond(at, Compass.VEHICLE_COLOR, 5.0)
		_label(service.config.display_name, at + Vector2(9, 4), Compass.VEHICLE_COLOR)
	for t: Dictionary in service.tags:
		var at := world_to_map(t["pos"])
		var color: Color = DroneOverlay.COLORS[int(t["kind"])]
		draw_circle(at, 6.0, Color("081822"))
		match int(t["kind"]):
			DroneService.Tag.DEPOSIT:
				_diamond(at, color, 4.5)
			DroneService.Tag.CREATURE:
				draw_circle(at, 3.5, color)
			_:
				draw_colored_polygon(PackedVector2Array([at + Vector2(0, -5), at + Vector2(5, 4), at + Vector2(-5, 4)]), color)
		if view_span < TAG_NAME_SPAN:
			_label(service.tag_label(t), at + Vector2(9, 4), color, false)


func _diamond(p: Vector2, color: Color, r: float) -> void:
	_mark(p, r)
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)]), color)


## Keeps names off a marker of radius `r` at `p`.
func _mark(p: Vector2, r: float) -> void:
	_marks.append(Rect2(p - Vector2.ONE * r * MARK_SHARE, Vector2.ONE * r * 2.0 * MARK_SHARE))


## Arrow pointing where the player looks (yaw 0 = north/up).
func _arrow(p: Vector2, yaw: float, color: Color, local: bool) -> void:
	var r := 9.0 if local else 7.0
	_mark(p, r)
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var side := Vector2(-fwd.y, fwd.x)
	var pts := PackedVector2Array([p + fwd * r, p - fwd * r * 0.6 + side * r * 0.6, p - fwd * r * 0.25, p - fwd * r * 0.6 - side * r * 0.6])
	if local:
		draw_circle(p, r + 3.0, Color(1, 1, 1, 0.35))
	draw_colored_polygon(pts, color)


## Names a marker. Drawn once every marker is known, so names can keep clear of them all.
func _label(t: String, at: Vector2, color: Color, may_move: bool = true) -> void:
	_waiting.append({"text": t, "at": at, "color": color, "may_move": may_move})


## Draws a label, moving it down past any label or marker it would overlap (or leaving it out when it may
## not move).
func _place_label(t: String, at: Vector2, color: Color, may_move: bool = true) -> void:
	if _font == null or not Rect2(Vector2.ZERO, size).grow(LABEL_FLIP_GAP).has_point(at):
		return
	var sz := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var rect := Rect2(at - Vector2(0, sz.y * 0.75), sz)
	if rect.end.x > size.x:
		rect.position.x = maxf(0.0, at.x - sz.x - LABEL_FLIP_GAP)
	var moved := true
	while moved:
		moved = false
		for r: Rect2 in _labels + _marks:
			if r.intersects(rect):
				if not may_move:
					return
				rect.position.y = r.end.y + 1.0
				moved = true
	_labels.append(rect)
	var home := at
	at = Vector2(rect.position.x, rect.position.y + sz.y * 0.75)
	if at.y - home.y > LEADER_FROM:
		draw_line(home - Vector2(3, 4), at - Vector2(3, 4), Color(color, 0.6), 1.0)
	draw_string_outline(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 3, Color(0, 0, 0, 0.7))
	draw_string(_font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)


## A player's chosen suit colour (a stable per-key colour without a player service).
func _color_of(player_key: String) -> Color:
	return world.players.color_of(player_key) if world != null and world.players != null \
		else AstronautModel.color_for_key(player_key)
