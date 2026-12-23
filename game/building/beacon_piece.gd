class_name BeaconPiece
extends StaticBody3D
## Navigation beacon: a pole with a tall light beam in its builder's suit colour, visible from far
## away and shown on everyone's compass. Pure visual + collision; the registry entry (owner, position)
## comes from BuildService on every peer.

## Model: tools/blender/base_machines.py (its top is at BuildConfig.beacon_height).
const MODEL := "res://assets/models/building/beacon.glb"
const LENS_HEIGHT := 2.03
const LENS_GLOW := 1.4

var config: BuildConfig
var _beam_mat: StandardMaterial3D
var _lens_mat: StandardMaterial3D
var _light: OmniLight3D


## Footprint for placement checks: without it BuildService assumes a cube reaching below the ground, which
## always hits the foundation it stands on.
func get_local_bounds() -> AABB:
	var cfg := BuildConfig.load_default()
	var r := cfg.beacon_pole_radius * 2.0
	return AABB(Vector3(-r, 0.0, -r), Vector3(r * 2.0, cfg.beacon_height, r * 2.0))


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
	PropModel.add_part(self, MODEL, "Model")
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.roughness = 0.3
	_lens_mat.emission_enabled = true
	_lens_mat.emission_energy_multiplier = LENS_GLOW
	PropModel.add_part(self, MODEL, "Lens", Vector3(0, LENS_HEIGHT, 0), _lens_mat)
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
	_beam_mat = beam_mat
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = color
	light.omni_range = config.tether_light_range * 2.0
	light.position.y = config.beacon_height
	add_child(light)
	_light = light
	refresh_color()
	if vw != null and vw.players != null:
		vw.players.suit_color_changed.connect(func(_k: String, _c: String) -> void: refresh_color())


## Re-tint the beam and light with the owner's current suit colour (colour changed, or it arrived late).
func refresh_color() -> void:
	if _beam_mat == null or _light == null:
		return
	var color := get_color()
	_beam_mat.albedo_color = Color(color, config.beacon_beam_alpha)
	_lens_mat.albedo_color = color
	_lens_mat.emission = color
	_light.light_color = color


## The builder's chosen suit colour (same as their astronaut and the compass).
func get_color() -> Color:
	var w := World.of(self)
	if w != null and w.building != null and has_meta("entity_id"):
		var owner_key := w.building.get_piece_owner(int(get_meta("entity_id")))
		if w.players != null:
			return w.players.color_of(owner_key)
		return AstronautModel.color_for_key(owner_key)
	return AstronautModel.SUIT_COLORS[0]
