class_name LampPiece
extends StaticBody3D
## Glow lamp: a post with a glow crystal on top. Lights `BuildConfig.lamp_radius`; night predators
## stay out of the light (BuildService.is_lamp_lit is a World light provider). Visual + collision only.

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
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.05
	pm.bottom_radius = 0.12
	pm.height = config.lamp_height
	post.mesh = pm
	post.position.y = config.lamp_height * 0.5
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = config.tether_pole_color
	post.material_override = post_mat
	add_child(post)
	var crystal := MeshInstance3D.new()
	var cm := PrismMesh.new()
	cm.size = Vector3(0.22, 0.4, 0.22)
	crystal.mesh = cm
	crystal.position.y = config.lamp_height + 0.2
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = config.lamp_color
	cmat.emission_enabled = true
	cmat.emission = config.lamp_color
	cmat.emission_energy_multiplier = 2.0
	crystal.material_override = cmat
	add_child(crystal)
	var light := OmniLight3D.new()
	light.light_color = config.lamp_color
	light.light_energy = config.lamp_energy
	light.omni_range = config.lamp_radius
	light.shadow_enabled = false
	light.position.y = config.lamp_height + 0.3
	add_child(light)
