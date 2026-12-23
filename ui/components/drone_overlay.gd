class_name DroneOverlay
extends Control
## Over the picture of the recon drone: brackets on what it has tagged, and static as the link fades.
## Nothing here exists outside the drone view.

const SHADER := preload("res://ui/components/drone_static.gdshader")
const MAX_MARKS := 10
const MARK_RANGE := 90.0
const HALF := 9.0
const ARM := 5.0
const FONT_SIZE := 13
## Static begins at this link quality.
const STATIC_FROM := 0.35
const COLORS: Dictionary = {DroneService.Tag.DEPOSIT: Color("ffbd62"), DroneService.Tag.CREATURE: Color("ff7b6b"), DroneService.Tag.HAZARD: Color("ffe26a")}

var world: World
var gauge: DroneGauge
var _static: ColorRect
var _font: Font


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_static = ColorRect.new()
	_static.set_anchors_preset(Control.PRESET_FULL_RECT)
	_static.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_static.visible = false
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	_static.material = mat
	add_child(_static)


func _ready() -> void:
	_font = get_theme_default_font()


func _process(_delta: float) -> void:
	var on := world != null and world.power != null and world.power.drones.get_local_drone() != null
	if on != visible:
		visible = on
	if not on:
		return
	var strength := static_strength(gauge.quality)
	_static.visible = strength > 0.0
	if strength > 0.0:
		(_static.material as ShaderMaterial).set_shader_parameter(&"strength", strength)
	queue_redraw()


static func static_strength(quality: float) -> float:
	return clampf(1.0 - quality / STATIC_FROM, 0.0, 1.0)


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if world == null or camera == null or _font == null:
		return
	var service := world.power.drones
	var from := camera.global_position
	var left := MAX_MARKS
	for i in range(service.tags.size() - 1, -1, -1):
		var t: Dictionary = service.tags[i]
		var pos: Vector3 = t["pos"]
		var dist := from.distance_to(pos)
		if dist > MARK_RANGE or camera.is_position_behind(pos):
			continue
		var at := camera.unproject_position(pos + Vector3.UP * 0.8)
		if not Rect2(Vector2.ZERO, size).has_point(at):
			continue
		var color: Color = COLORS[int(t["kind"])]
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var corner := at + Vector2(sx, sy) * HALF
				draw_line(corner, corner - Vector2(sx * ARM, 0), color, 1.5)
				draw_line(corner, corner - Vector2(0, sy * ARM), color, 1.5)
		var text := "%s  %d m" % [service.tag_label(t), roundi(dist)]
		draw_string_outline(_font, at + Vector2(HALF + 5.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color(0, 0, 0, 0.7))
		draw_string(_font, at + Vector2(HALF + 5.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
		left -= 1
		if left <= 0:
			return
