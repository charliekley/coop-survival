class_name ControlsList
extends GridContainer
## Two-column key reference ("Key | What it does") read from the live InputMap, so it always shows the
## real bindings. Used by the pause screen's Controls page.

## [action, description] in display order; "a,b,c" shows several actions' keys in one row.
## Actions missing from the InputMap are skipped.
const ENTRIES: Array[Array] = [
	["move_forward,move_left,move_back,move_right", "Move"], ["jump", "Jump (hold mid-air with a Thruster Pack to fly)"],
	["sprint", "Sprint (uses stamina)"], ["crouch", "Crouch"], ["primary", "Use held tool (hit, mine, hold to scan) / place piece"],
	["secondary", "Cancel placing a piece"], ["interact", "Interact: doors, crates, machines, cots, logs"],
	["consume", "Eat or drink the selected hotbar item"], ["drop_item", "Drop the selected item"],
	["hotbar_next", "Next hotbar slot (also 1-8)"], ["hotbar_prev", "Previous hotbar slot"],
	["inventory", "Inventory and crafting"], ["build_menu", "Build menu"], ["rotate_piece", "Rotate the piece you're placing"],
	["deconstruct", "Dismantle · Shift to move machine"], ["research", "Research: blueprints and hints"],
	["logs", "Data logs"], ["map", "Map"], ["interact,rotate_piece,secondary", "In a vehicle: get out, open its panel, chase view"],
	["interact,flashlight,rotate_piece", "Recon drone: let go of it, its light, swap in a power cell"],
	["ping", "Ping where you're looking (co-op)"],
	["flashlight", "Flashlight / vehicle headlight"], ["toggle_debug", "Debug overlay (FPS)"], ["pause", "Pause menu"],
]
const KEY_COLUMN_WIDTH := 150.0


func _ready() -> void:
	if get_child_count() > 0:
		return
	columns = 2
	add_theme_constant_override(&"h_separation", UiStyle.SPACING * 2)
	for e: Array in ENTRIES:
		var keys := row_keys(str(e[0]))
		if keys == "":
			continue
		var k := UiStyle.label(keys, UiStyle.VARIATION_GOOD)
		k.custom_minimum_size.x = KEY_COLUMN_WIDTH
		add_child(k)
		add_child(UiStyle.label(str(e[1])))


## Keys for an ENTRIES action field: one action's bindings, or "a,b,c" -> each one's keys, space separated.
static func row_keys(actions: String) -> String:
	var parts: PackedStringArray = []
	for a: String in actions.split(","):
		var k := keys_for(a)
		if k != "":
			parts.append(k)
	return " ".join(parts)


## Human-readable bindings of `action` ("W", "Left Mouse", "Shift"...), joined with " / ". "" if none.
static func keys_for(action: String) -> String:
	if not InputMap.has_action(action):
		return ""
	var names: PackedStringArray = []
	for ev: InputEvent in InputMap.action_get_events(action):
		var n := event_name(ev)
		if n != "" and not names.has(n):
			names.append(n)
	return " / ".join(names)


static func event_name(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return OS.get_keycode_string(code)
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "Left Mouse"
			MOUSE_BUTTON_RIGHT:
				return "Right Mouse"
			MOUSE_BUTTON_MIDDLE:
				return "Middle Mouse"
			MOUSE_BUTTON_WHEEL_UP:
				return "Wheel Up"
			MOUSE_BUTTON_WHEEL_DOWN:
				return "Wheel Down"
	return ""
