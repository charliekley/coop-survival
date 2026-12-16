class_name StatBar
extends HBoxContainer
## One survival stat: coloured bar plus a value label. Can pulse as a warning.

const LABEL_WIDTH := 78.0
const BAR_SIZE := Vector2(220, 12)
const PULSE_SPEED := 6.0

var stat_color: Color = UiStyle.COLOR_TEAL
var warn_threshold: float = 0.25

var _caption: Label
var _bar: ProgressBar
var _value: Label
var _fill: StyleBoxFlat
var _warning: bool = false


func setup(caption: String, color: Color) -> void:
	stat_color = color
	add_theme_constant_override(&"separation", 6)
	_caption = UiStyle.label(caption, UiStyle.VARIATION_SMALL)
	_caption.custom_minimum_size.x = LABEL_WIDTH
	add_child(_caption)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = BAR_SIZE
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fill = (UiStyle.get_theme().get_stylebox(&"fill", &"ProgressBar") as StyleBoxFlat).duplicate() as StyleBoxFlat
	_fill.bg_color = color
	_bar.add_theme_stylebox_override(&"fill", _fill)
	add_child(_bar)
	_value = UiStyle.label("", UiStyle.VARIATION_SMALL)
	_value.custom_minimum_size.x = 56
	add_child(_value)


## Narrows (or restores) the coloured bar so the row fits small windows; never wider than BAR_SIZE.
func set_bar_width(width: float) -> void:
	if _bar != null:
		_bar.custom_minimum_size.x = minf(width, BAR_SIZE.x)


## Width of the row apart from the bar (caption, value, separations).
func get_chrome_width() -> float:
	return get_combined_minimum_size().x - (_bar.custom_minimum_size.x if _bar != null else 0.0)


## value/max_value in stat units; `value_text` overrides the label (e.g. "45s").
func set_value(value: float, max_value: float, value_text: String = "") -> void:
	_bar.max_value = maxf(max_value, 1.0)
	_bar.value = clampf(value, 0.0, _bar.max_value)
	_value.text = value_text if value_text != "" else str(roundi(value))
	var low := max_value > 0.0 and value / max_value < warn_threshold
	if _warning and not low:
		_fill.bg_color = stat_color
		_value.modulate = Color.WHITE
	_warning = low
	set_process(low)


func is_warning() -> bool:
	return _warning


func get_fraction() -> float:
	return _bar.value / _bar.max_value if _bar.max_value > 0.0 else 0.0


func _process(_delta: float) -> void:
	if _fill == null:
		return
	if _warning:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * PULSE_SPEED)
		_fill.bg_color = stat_color.lerp(UiStyle.COLOR_AMBER, pulse)
		_value.modulate = UiStyle.COLOR_AMBER.lerp(Color.WHITE, 1.0 - pulse)

