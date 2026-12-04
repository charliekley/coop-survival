extends Node
## Entry scene. All flow is handled by the App autoload.


func _ready() -> void:
	App.boot(self)
