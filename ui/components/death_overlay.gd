class_name DeathOverlay
extends Control
## Full-screen "You died" overlay: what killed you, a tip to avoid it, and a Respawn button.

signal respawn_pressed

const RESPAWN_POD := "Respawn at the pod"
const RESPAWN_COT := "Respawn at your cot"
const BACKPACK_LINE := "Your backpack is waiting where you fell."
## SurvivalService death cause -> [what happened, how to avoid it].
const CAUSES: Dictionary = {
	"suffocation": ["You ran out of oxygen.", "Chain O2 tethers from the pod or a base, or craft an O2 tank."],
	"dehydration": ["You died of thirst.", "Drink water bulbs (Q on the hotbar); a powered Water Condenser makes filtered water."],
	"starvation": ["You starved.", "Eat bio-paste or cook a Hearty Stew in a Field Cooker."],
	"creature": ["You were killed by a creature.", "Fight with a knife or pickaxe, hide in a closed base, or stay inside a Glow Lamp's light at night."],
}

var _cause: Label
var _respawn: Button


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
	_cause = UiStyle.label(BACKPACK_LINE, UiStyle.VARIATION_DIM)
	_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cause.name = "CauseLabel"
	box.add_child(_cause)
	var btn := UiStyle.button(RESPAWN_POD, &"AccentButton")
	btn.name = "RespawnButton"
	_respawn = btn
	btn.pressed.connect(func() -> void: respawn_pressed.emit())
	box.add_child(btn)


## Shows what killed you (a SurvivalService cause id; unknown ids just show the backpack line).
func set_cause(cause: String) -> void:
	var lines: Array = CAUSES.get(cause, [])
	_cause.text = BACKPACK_LINE if lines.is_empty() else "%s %s\nTip: %s" % [lines[0], BACKPACK_LINE, lines[1]]


func get_cause_text() -> String:
	return _cause.text


## Labels the button with where you'll come back (your cot if you set one and it still stands).
func set_respawn_at_cot(at_cot: bool) -> void:
	_respawn.text = RESPAWN_COT if at_cot else RESPAWN_POD


func get_respawn_text() -> String:
	return _respawn.text
