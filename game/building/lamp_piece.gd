class_name LampPiece
extends StaticBody3D
## Glow lamp: a post with a glow crystal on top. Lights `BuildConfig.lamp_radius`; night predators
## stay out of the light (BuildService.is_lamp_lit is a World light provider). Visual + collision only.

## Model: tools/blender/base_machines.py (the claw is at BuildConfig.lamp_height).
const MODEL := "res://assets/models/building/glow_lamp.glb"

var config: BuildConfig


func _ready() -> void:
	config = BuildConfig.load_default()
	collision_layer = 4
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.15
	cyl.height = config.lamp_height
	shape.shape = cyl
	shape.position.y = config.lamp_height * 0.5
	add_child(shape)
	var w := World.of(self)
	if (w != null and not w.wants_visuals()) or DisplayServer.get_name() == "headless":
		return
	PropModel.add_part(self, MODEL, "Model")
	PropModel.add_part(self, MODEL, "Crystal", Vector3(0, config.lamp_height + 0.2, 0), config.lamp_material())
	var light := OmniLight3D.new()
	light.light_color = config.lamp_color
	light.light_energy = config.lamp_energy
	light.omni_range = config.lamp_radius
	light.shadow_enabled = false
	light.position.y = config.lamp_height + 0.3
	add_child(light)
