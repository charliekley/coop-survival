class_name StormDust
extends GPUParticles3D
## Wind-blown dust around the active camera during a dust storm. Follows the camera every frame;
## `set_amount_fraction(0..1)` scales how much dust is visible (0 stops emitting).

@export var max_particles: int = 700
@export var box_extents: Vector3 = Vector3(18, 6, 18)
@export var wind: Vector3 = Vector3(1.0, -0.05, 0.35)
@export var wind_speed: Vector2 = Vector2(9.0, 15.0)
@export var particle_size: float = 0.07
@export var particle_lifetime: float = 2.5
## Dust this close to the camera is clear, and full strength this far away: outdoors, and in a shelter
## (so it blows past the window, not through the room).
@export var clear_outdoors: Vector2 = Vector2(0.3, 1.0)
@export var clear_indoors: Vector2 = Vector2(4.0, 7.0)
@export var dust_color: Color = Color(0.85, 0.6, 0.38, 0.55)


var indoors: bool = false:
	set(value):
		indoors = value
		_apply_clear_zone()
var _mat: StandardMaterial3D


func _init() -> void:
	name = "StormDust"
	amount = max_particles
	lifetime = particle_lifetime
	emitting = false
	local_coords = false
	visibility_aabb = AABB(-box_extents * 2.0, box_extents * 4.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = box_extents
	pm.direction = wind.normalized()
	pm.spread = 8.0
	pm.initial_velocity_min = wind_speed.x
	pm.initial_velocity_max = wind_speed.y
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(particle_size * 3.0, particle_size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = dust_color
	mat.disable_fog = false
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_mat = mat
	_apply_clear_zone()
	quad.material = mat
	draw_pass_1 = quad


func _apply_clear_zone() -> void:
	if _mat == null:
		return
	var zone := clear_indoors if indoors else clear_outdoors
	_mat.distance_fade_min_distance = zone.x
	_mat.distance_fade_max_distance = zone.y


func set_amount_fraction(f: float) -> void:
	f = clampf(f, 0.0, 1.0)
	amount_ratio = f
	emitting = f > 0.0


func _process(_delta: float) -> void:
	if not emitting:
		return
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		global_position = cam.global_position + wind.normalized() * -box_extents.x * 0.5
