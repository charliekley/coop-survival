class_name ResourceNode
extends StaticBody3D
## One harvestable world object (visual + collision + Interactable). Built in code by the
## GatherService on every peer; carries no gameplay state except alive/dead.
## Physics: layer 4 "interactable" (bit 8); solid nodes (rocks, ore, debris) also layer 1 (bit 1).

const LAYER_WORLD: int = 1
const LAYER_INTERACTABLE: int = 8

var node_id: int = 0
var def: ResourceNodeDef
var alive: bool = true
## A floor was built over it: hidden until that is dismantled (every peer works this out itself).
var covered: bool = false

var _visual: Node3D
var _collision: CollisionShape3D
var _interactable: NodeInteractable
var _solid: bool = false
var _casts_shadows: bool = false
var _punch_tween: Tween
var _punch_duration: float = 0.16
var _punch_scale: float = 0.86


## `on_use` is called as on_use.call(node_id, held_item_id) when the local player hits the node.
func setup(p_id: int, p_def: ResourceNodeDef, pos: Vector3, yaw: float, node_scale: float, visuals: NodeVisuals,
		rng: RandomNumberGenerator, config: GatherConfig, on_use: Callable) -> void:
	node_id = p_id
	def = p_def
	name = "Node_%d" % p_id
	position = pos
	rotation.y = yaw
	scale = Vector3.ONE * node_scale
	_punch_duration = config.punch_duration_s
	_punch_scale = config.punch_scale
	_solid = visuals.is_solid(p_def)
	collision_layer = LAYER_INTERACTABLE | (LAYER_WORLD if _solid else 0)
	collision_mask = 0

	_visual = visuals.build(p_def, rng)
	add_child(_visual)
	_casts_shadows = config.shadow_placements.has(p_def.placement)
	set_shadows(true)

	var size := visuals.collision_size(p_def)
	var shape := CylinderShape3D.new()
	shape.radius = size.x
	shape.height = size.y
	_collision = CollisionShape3D.new()
	_collision.shape = shape
	_collision.position = Vector3(0, size.y * 0.5, 0)
	add_child(_collision)

	var it := NodeInteractable.new()
	it.def = p_def
	_interactable = it
	it.name = "Interactable"
	it.use_prompt = _prompt_for(p_def, config)
	it.target_id = p_id
	it.used.connect(func(_player: Player, item_id: String) -> void: on_use.call(p_id, item_id))
	add_child(it)

	if not p_def.scannable_id.is_empty():
		var sc := Scannable.new()
		sc.name = "Scannable"
		sc.scannable_id = p_def.scannable_id
		sc.instance_key = "node_%d" % p_id
		add_child(sc)


static func _prompt_for(p_def: ResourceNodeDef, config: GatherConfig) -> String:
	var verb: String = str(config.tool_prompts.get(p_def.tool_kind, "Harvest"))
	if p_def.tool_kind.is_empty():
		verb = str(config.placement_prompts.get(p_def.placement, verb))
	return "%s %s" % [verb, p_def.display_name]


## Visuals stop drawing beyond `distance` meters (0 = always drawn). Models with a simple far mesh swap to
## it at `far_from` meters (0 = never).
func set_draw_distance(distance: float, far_from: float = 0.0) -> void:
	if _visual == null:
		return
	var far := _visual.get_node_or_null(NodeVisuals.FAR_MODEL) as MeshInstance3D
	var swap := far != null and far_from > 0.0 and (distance <= 0.0 or far_from < distance)
	for g: Node in _visual.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).visibility_range_end = far_from if swap and g != far else distance
	if far != null:
		far.visible = swap
		far.visibility_range_begin = far_from if swap else 0.0


## Graphics preset switch for shadows; only placements in GatherConfig.shadow_placements ever cast them.
func set_shadows(enabled: bool) -> void:
	if _visual == null:
		return
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled and _casts_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for g: Node in _visual.find_children("*", "GeometryInstance3D", true, false):
		(g as GeometryInstance3D).cast_shadow = mode


func set_alive(value: bool) -> void:
	alive = value
	if _visual is CacheVisual:
		# An opened case stays where it is, lid up, so everyone can see it has been emptied.
		(_visual as CacheVisual).set_open(not value)
		_interactable.emptied = not value
		return
	var shown := value and not covered
	visible = shown
	collision_layer = (LAYER_INTERACTABLE | (LAYER_WORLD if _solid else 0)) if shown else 0
	_collision.disabled = not shown
	if shown and _visual:
		_visual.scale = Vector3.ONE


func set_covered(value: bool) -> void:
	if value == covered:
		return
	covered = value
	set_alive(alive)


## Client feedback: quick squash of the visual.
func punch() -> void:
	if _visual == null or not alive or not is_inside_tree():
		return
	if _punch_tween and _punch_tween.is_valid():
		_punch_tween.kill()
	_visual.scale = Vector3.ONE * _punch_scale
	_punch_tween = create_tween()
	_punch_tween.tween_property(_visual, "scale", Vector3.ONE, _punch_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if def != null:
		HitChips.burst(self, def.color)
