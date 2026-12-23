extends SceneTree
## Lead-only tool: writes the input map into project.godot.
## Run: godot --headless --path . -s tools/setup_input_map.gd

const KEYS := {
	"move_forward": [KEY_W], "move_back": [KEY_S], "move_left": [KEY_A], "move_right": [KEY_D],
	"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "crouch": [KEY_CTRL],
	"interact": [KEY_E], "inventory": [KEY_TAB, KEY_I], "build_menu": [KEY_B],
	"research": [KEY_J], "logs": [KEY_L], "rotate_piece": [KEY_R], "deconstruct": [KEY_X],
	"flashlight": [KEY_F], "pause": [KEY_ESCAPE], "drop_item": [KEY_G], "consume": [KEY_Q],
	"hotbar_1": [KEY_1], "hotbar_2": [KEY_2], "hotbar_3": [KEY_3], "hotbar_4": [KEY_4],
	"hotbar_5": [KEY_5], "hotbar_6": [KEY_6], "hotbar_7": [KEY_7], "hotbar_8": [KEY_8],
	"toggle_debug": [KEY_F3], "map": [KEY_M], "ping": [KEY_T],
}
const MOUSE := {
	"primary": [MOUSE_BUTTON_LEFT], "secondary": [MOUSE_BUTTON_RIGHT],
	"hotbar_next": [MOUSE_BUTTON_WHEEL_DOWN], "hotbar_prev": [MOUSE_BUTTON_WHEEL_UP],
}


func _initialize() -> void:
	for action: String in KEYS:
		var events: Array = []
		for k: int in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			events.append(ev)
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.5, "events": events})
	for action: String in MOUSE:
		var events: Array = []
		for b: int in MOUSE[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = b
			events.append(ev)
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.5, "events": events})
	print("save: ", ProjectSettings.save())
	quit()
