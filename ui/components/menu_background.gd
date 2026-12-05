class_name MenuBackground
extends Control
## Subtle animated backdrop for the main menu: night-sky gradient, drifting twinkling stars and a
## slowly turning alien planet. Purely decorative.

const STAR_COUNT := 140
const SKY_TOP := Color(0.02, 0.03, 0.08)
const SKY_BOTTOM := Color(0.05, 0.12, 0.17)
const PLANET_COLOR := Color(0.08, 0.30, 0.34)
const GLOW_COLOR := Color(0.25, 0.85, 0.78, 0.05)
const DRIFT_SPEED := 6.0
const PLANET_RADIUS_FRACTION := 0.32

var _stars: Array[Vector3] = []  # x, y in 0..1, z = depth 0.2..1
var _time: float = 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in STAR_COUNT:
		_stars.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.2, 1.0)))


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var s := size
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), s, Vector2(0, s.y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM]))
	for st: Vector3 in _stars:
		var x := fposmod(st.x * s.x - _time * DRIFT_SPEED * st.z, s.x)
		var twinkle := 0.6 + 0.4 * sin(_time * 1.5 + st.x * 40.0)
		draw_circle(Vector2(x, st.y * s.y), 0.6 + st.z * 1.4, Color(0.8, 0.95, 1.0, 0.55 * st.z * twinkle))
	var radius := s.y * PLANET_RADIUS_FRACTION
	var center := Vector2(s.x * 0.78, s.y * 0.72 + sin(_time * 0.2) * 6.0)
	for i in 6:
		draw_circle(center, radius * (1.0 + 0.12 * (i + 1)), GLOW_COLOR)
	draw_circle(center, radius, PLANET_COLOR)
	draw_circle(center + Vector2(radius * 0.18, -radius * 0.12), radius * 0.78, PLANET_COLOR.lightened(0.08))
	draw_arc(center, radius, 0.0, TAU, 96, UiStyle.COLOR_TEAL * Color(1, 1, 1, 0.35), 2.0, true)
