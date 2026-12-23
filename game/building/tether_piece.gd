class_name TetherPiece
extends StaticBody3D
## Oxygen tether: a cheap pole that carries breathable air out from the pod or a base.
## A tether is ACTIVE when it links back (within `BuildConfig.tether_link_range`, tether to tether)
## to an anchor: the escape pod or a base foundation. Active tethers make the air breathable within
## `tether_air_radius`. The network logic lives in BuildService (it runs on every peer from the
## replicated piece list); this node is only the visual + collision.

## Model: tools/blender/base_machines.py (its head is at BuildConfig.tether_height).
const MODEL := "res://assets/models/building/o2_tether.glb"

var config: BuildConfig
var active: bool = false
var _tip: MeshInstance3D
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
	PropModel.add_part(self, MODEL, "Model")
	_tip = PropModel.add_part(self, MODEL, "Tip", Vector3(0, config.tether_height, 0), config.tether_material(false))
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
	if _tip == null:
		return
	_tip.material_override = config.tether_material(active)
	_light.visible = active
