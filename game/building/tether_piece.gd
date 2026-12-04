class_name TetherPiece
extends StaticBody3D
## Oxygen tether: a cheap pole that carries breathable air out from the pod or a base.
## A tether is ACTIVE when it links back (within `BuildConfig.tether_link_range`, tether to tether)
## to an anchor: the escape pod or a base foundation. Active tethers make the air breathable within
## `tether_air_radius`. The network logic lives in BuildService (it runs on every peer from the
## replicated piece list); this node is only the visual + collision.

var config: BuildConfig
var active: bool = false
var _tip_mat: StandardMaterial3D
var _light: OmniLight3D


func _ready() -> void:
	config = BuildConfig.load_default()
	collision_layer = 4
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = config.tether_pole_radius * 2.0
	cyl.height = config.tether_height
	shape.shape = cyl
	shape.position.y = config.tether_height * 0.5
	add_child(shape)
	var vw := World.of(self)
	if (vw != null and not vw.wants_visuals()) or DisplayServer.get_name() == "headless":
		return
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = config.tether_pole_radius
	pm.bottom_radius = config.tether_pole_radius * 1.6
	pm.height = config.tether_height
	pole.mesh = pm
	pole.position.y = config.tether_height * 0.5
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = config.tether_pole_color
	pole.material_override = pole_mat
	add_child(pole)
	var tip := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = config.tether_pole_radius * 3.0
	sm.height = sm.radius * 2.0
	tip.mesh = sm
	tip.position.y = config.tether_height
	_tip_mat = StandardMaterial3D.new()
	_tip_mat.emission_enabled = true
	tip.material_override = _tip_mat
	add_child(tip)
	_light = OmniLight3D.new()
	_light.light_color = config.tether_link_color
	_light.omni_range = config.tether_light_range
	_light.position.y = config.tether_height
	add_child(_light)
	var w := World.of(self)
	if w != null and w.building != null and has_meta("entity_id"):
		active = w.building.is_tether_active(int(get_meta("entity_id")))
	set_active(active)


func get_local_bounds() -> AABB:
	var c := BuildConfig.load_default()
	var r := c.tether_pole_radius * 3.0
	return AABB(Vector3(-r, 0.0, -r), Vector3(r * 2.0, c.tether_height, r * 2.0))


## Lit cyan when linked to an air source, dim red when not.
func set_active(value: bool) -> void:
	active = value
	if _tip_mat == null:
		return
	var c := config.tether_link_color if active else config.tether_inactive_color
	_tip_mat.albedo_color = c
	_tip_mat.emission = c
	_light.visible = active
