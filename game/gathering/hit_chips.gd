class_name HitChips
extends CPUParticles3D
## One-shot burst of small chips flying off a resource node when it is hit (local visual only,
## frees itself). Skipped on headless runs.

const AMOUNT := 14
const LIFETIME := 0.7
const CHIP_SIZE := 0.1
const SPEED := Vector2(2.0, 4.0)
const SPREAD_DEG := 55.0
const HEIGHT := 0.6


static func burst(parent: Node3D, color: Color) -> void:
	if parent == null or not parent.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var p := HitChips.new()
	p.amount = AMOUNT
	p.lifetime = LIFETIME
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = SPREAD_DEG
	p.initial_velocity_min = SPEED.x
	p.initial_velocity_max = SPEED.y
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var box := BoxMesh.new()
	box.size = Vector3.ONE * CHIP_SIZE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	box.material = mat
	p.mesh = box
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = parent.global_position + Vector3.UP * HEIGHT
	p.emitting = true
	p.finished.connect(p.queue_free)
