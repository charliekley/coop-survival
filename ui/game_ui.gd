extends CanvasLayer
## PLACEHOLDER in-game UI written by the lead for bootstrap. OWNER: agent H (replace freely).
## App calls bind_session(session) right after the session starts.

var session: Session

@onready var _info: Label = %Info


func bind_session(s: Session) -> void:
	session = s


func _process(_delta: float) -> void:
	if session == null or session.world == null or not session.world.is_configured():
		_info.text = "Connecting..."
		return
	var w := session.world
	_info.text = "%s  |  %s  |  players: %d" % [w.info.get("world_name", ""), w.time_service.get_clock_string(), session.players.size()]


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			App.leave()
