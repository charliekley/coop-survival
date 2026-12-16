class_name SurveyReticle
extends Control
## Draw at optical centre independently of any text layout. Only redraw on state changes.
const INK := Color(0.01, 0.035, 0.045, 0.86)
const RADIUS := 18.0
var _active := false
var _scan := -1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func set_target(active: bool) -> void:
	if active != _active:
		_active = active
		queue_redraw()


func set_progress(fraction: float) -> void:
	_scan = fraction
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var color := UiStyle.COLOR_TEAL if _active else Color.WHITE
	draw_circle(c, 3.0, INK, true, -1, true)
	draw_circle(c, 1.65, color, true, -1, true)
	if _scan >= 0.0:
		draw_arc(c, RADIUS, 0, TAU, 64, INK, 5.0, true)
		draw_arc(c, RADIUS, -PI * 0.5, TAU * _scan - PI * 0.5, 64, UiStyle.COLOR_TEAL, 3.0, true)
		return
	for i in 4:
		var d := Vector2.RIGHT.rotated(i * PI * 0.5)
		var p := c + d * 6.0
		var q := c + d * (13.0 if _active else 10.0)
		draw_line(p, q, INK, 3.3, true)
		draw_line(p, q, color, 1.5, true)
