class_name DeathOverlay
extends Control
## Full-screen "You died" overlay with a Respawn button.

signal respawn_pressed

var _cause: Label


func _init() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.25, 0.0, 0.0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)
	var title := UiStyle.label("YOU DIED", UiStyle.VARIATION_TITLE)
	title.add_theme_color_override(&"font_color", UiStyle.COLOR_RED)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_cause = UiStyle.label("Your backpack is waiting where you fell.", UiStyle.VARIATION_DIM)
	_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_cause)
	var btn := UiStyle.button("Respawn", &"AccentButton")
	btn.name = "RespawnButton"
	btn.pressed.connect(func() -> void: respawn_pressed.emit())
	box.add_child(btn)
