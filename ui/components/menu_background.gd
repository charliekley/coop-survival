class_name MenuBackground
extends Control
## Animated backdrop for the main menu: the key art (day, or night in the player's evening) with a
## slow pan and zoom, glowing spores drifting up, and a dark fade on the left so the buttons read.
## Falls back to a procedural night sky if the art is missing. Purely decorative.

const DAY_ART := "res://assets/textures/menu/menu_day.jpg"
const NIGHT_ART := "res://assets/textures/menu/menu_night.jpg"
## Local clock hours that show the night art: from NIGHT_FROM_HOUR until NIGHT_TO_HOUR.
const NIGHT_FROM_HOUR := 19
const NIGHT_TO_HOUR := 6

## Slow "Ken Burns" move: the art is drawn a little larger than the screen and drifts.
const ZOOM_MIN := 1.06
const ZOOM_MAX := 1.12
const ZOOM_PERIOD_S := 70.0
const PAN_PERIOD_S := 90.0

const SPORE_COUNT := 70
const SPORE_RISE_SPEED := 14.0
const SPORE_SWAY := 18.0
const SPORE_COLOR_DAY := Color(0.65, 1.0, 0.92, 0.45)
const SPORE_COLOR_NIGHT := Color(0.35, 0.95, 1.0, 0.7)

## Left-side fade behind the menu column, as a fraction of the screen width.
const SHADE_WIDTH_FRACTION := 0.55
const SHADE_ALPHA := 0.72
const SHADE_COLOR := Color(0.01, 0.02, 0.05)

# Fallback sky.
const STAR_COUNT := 140
const SKY_TOP := Color(0.02, 0.03, 0.08)
const SKY_BOTTOM := Color(0.05, 0.12, 0.17)
const DRIFT_SPEED := 6.0

var _art: Texture2D
var _night: bool = false
var _stars: Array[Vector3] = []  # fallback stars: x, y in 0..1, z = depth 0.2..1
var _spores: Array[Vector3] = []  # x, y in 0..1, z = size/brightness 0.3..1
var _time: float = 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in STAR_COUNT:
		_stars.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.2, 1.0)))
	for i in SPORE_COUNT:
		_spores.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.3, 1.0)))
	set_night(is_night_hour(int(Time.get_time_dict_from_system()["hour"])))


## True when the local clock hour should show the night art.
static func is_night_hour(hour: int) -> bool:
	return hour >= NIGHT_FROM_HOUR or hour < NIGHT_TO_HOUR


func set_night(night: bool) -> void:
	_night = night
	var path := NIGHT_ART if night else DAY_ART
	_art = load(path) as Texture2D if ResourceLoader.exists(path) else null
	queue_redraw()


func is_night() -> bool:
	return _night


func has_art() -> bool:
	return _art != null


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	if _art == null:
		_draw_fallback_sky()
	else:
		_draw_art()
	_draw_spores()
	_draw_shade()


## Rect that covers the whole control at the current zoom and pan.
func get_art_rect() -> Rect2:
	var s := size
	var tex := _art.get_size()
	var cover := maxf(s.x / tex.x, s.y / tex.y)
	var zoom := lerpf(ZOOM_MIN, ZOOM_MAX, 0.5 - 0.5 * cos(_time * TAU / ZOOM_PERIOD_S))
	var draw_size := tex * cover * zoom
	var slack := draw_size - s  # always >= 0 because zoom > 1
	var pan := Vector2(0.5 + 0.5 * sin(_time * TAU / PAN_PERIOD_S), 0.5 + 0.25 * sin(_time * TAU / PAN_PERIOD_S * 0.7))
	return Rect2(-slack * pan, draw_size)


func _draw_art() -> void:
	draw_texture_rect(_art, get_art_rect(), false)


func _draw_spores() -> void:
	var s := size
	var color := SPORE_COLOR_NIGHT if _night else SPORE_COLOR_DAY
	for sp: Vector3 in _spores:
		var y := fposmod(sp.y * s.y - _time * SPORE_RISE_SPEED * sp.z, s.y)
		var x := sp.x * s.x + sin(_time * 0.4 + sp.x * 30.0) * SPORE_SWAY * sp.z
		var pulse := 0.6 + 0.4 * sin(_time * 1.3 + sp.y * 25.0)
		var r := 1.0 + sp.z * 2.2
		draw_circle(Vector2(x, y), r * 3.0, color * Color(1, 1, 1, 0.12 * pulse))
		draw_circle(Vector2(x, y), r, color * Color(1, 1, 1, pulse * sp.z))


func _draw_shade() -> void:
	var s := size
	var w := s.x * SHADE_WIDTH_FRACTION
	var dark := Color(SHADE_COLOR, SHADE_ALPHA)
	var clear := Color(SHADE_COLOR, 0.0)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(w, 0), Vector2(w, s.y), Vector2(0, s.y)]),
		PackedColorArray([dark, clear, clear, dark]))


func _draw_fallback_sky() -> void:
	var s := size
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM]))
	for st: Vector3 in _stars:
		var x := fposmod(st.x * s.x - _time * DRIFT_SPEED * st.z, s.x)
		var twinkle := 0.6 + 0.4 * sin(_time * 1.5 + st.x * 40.0)
		draw_circle(Vector2(x, st.y * s.y), 0.6 + st.z * 1.4, Color(0.8, 0.95, 1.0, 0.55 * st.z * twinkle))
