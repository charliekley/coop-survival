class_name TraitPips
extends Control
## A trait level as filled squares out of SeedGenes.MAX_LEVEL.

const PIP := Vector2(16, 11)
const GAP := 4.0
const EMPTY := Color(0.25, 0.85, 0.78, 0.16)

var _level := 0
var _tint := UiStyle.COLOR_TEAL


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(SeedGenes.MAX_LEVEL * (PIP.x + GAP) - GAP, PIP.y)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func set_level(level: int, tint: Color = UiStyle.COLOR_TEAL) -> void:
	if level == _level and tint == _tint:
		return
	_level = level
	_tint = tint
	queue_redraw()


func _draw() -> void:
	for i in SeedGenes.MAX_LEVEL:
		draw_rect(Rect2(Vector2(i * (PIP.x + GAP), 0), PIP), _tint if i < _level else EMPTY)
