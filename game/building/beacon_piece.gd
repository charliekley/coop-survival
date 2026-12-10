class_name BeaconPiece
extends StaticBody3D
## Navigation beacon: a pole with a tall light beam in its builder's suit colour, visible from far
## away and shown on everyone's compass. Pure visual + collision; the registry entry (owner, position)
## comes from BuildService on every peer.

var config: BuildConfig


func _ready() -> void:
	config = BuildConfig.load_default()
	collision_layer = 4
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = config.beacon_pole_radius * 2.0
	cyl.height = config.beacon_height
	shape.shape = cyl
	shape.position.y = config.beacon_height * 0.5
	add_child(shape)
	var vw := World.of(self)
	if (vw != null and not vw.wants_visuals()) or DisplayServer.get_name() == "headless":
		return
	var color := get_color()
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = config.beacon_pole_radius
	pm.bottom_radius = config.beacon_pole_radius * 1.5
	pm.height = config.beacon_height
	pole.mesh = pm
	pole.position.y = config.beacon_height * 0.5
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = config.tether_pole_color
	pole.material_override = pole_mat
	add_child(pole)
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = config.beacon_beam_radius
	bm.bottom_radius = config.beacon_beam_radius
	bm.height = config.beacon_beam_height
	bm.cap_top = false
	bm.cap_bottom = false
	beam.mesh = bm
	beam.position.y = config.beacon_height + config.beacon_beam_height * 0.5
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam_mat.albedo_color = Color(color, config.beacon_beam_alpha)
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = color
	light.omni_range = config.tether_light_range * 2.0
	light.position.y = config.beacon_height
	add_child(light)


## The builder's suit colour (same palette as the astronauts and the compass).
func get_color() -> Color:
	var w := World.of(self)
	if w != null and w.building != null and has_meta("entity_id"):
		return AstronautModel.color_for_key(w.building.get_piece_owner(int(get_meta("entity_id"))))
	return AstronautModel.SUIT_COLORS[0]
