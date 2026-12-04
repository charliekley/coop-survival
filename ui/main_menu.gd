extends Control
## PLACEHOLDER main menu written by the lead for bootstrap. OWNER: agent H (replace freely,
## keep calling the App API: App.start_solo / App.host / App.join).

@onready var _status: Label = %Status
@onready var _world: LineEdit = %WorldName
@onready var _address: LineEdit = %Address


func _ready() -> void:
	_world.text = str(Settings.get_value("last_world", "dev")) if str(Settings.get_value("last_world", "")) != "" else "dev"
	_address.text = str(Settings.get_value("last_join_address", "127.0.0.1"))
	%Solo.pressed.connect(func() -> void: App.start_solo(_opts()))
	%Host.pressed.connect(func() -> void: App.host("enet", _opts()))
	%Join.pressed.connect(func() -> void:
		Settings.set_value("last_join_address", _address.text)
		App.join("enet", _address.text))
	%Quit.pressed.connect(func() -> void: get_tree().quit())


func _opts() -> Dictionary:
	Settings.set_value("last_world", _world.text)
	return {"world_name": _world.text, "new": false}


func show_message(msg: String) -> void:
	_status.text = msg
