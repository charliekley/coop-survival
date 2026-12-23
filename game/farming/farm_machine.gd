class_name FarmMachine
extends Machine
## Base of the unpowered farming machines (water collector, growbeds): shared config, a dynamic
## prompt, reach validation and the visuals plumbing. The host simulates in machine_tick (called by
## PowerService every physics frame, so they keep working while nobody is near); clients mirror the
## replicated properties and redraw. Requests are RPCs on the machine node itself (same path on all peers).

## Level shown in build menu pictures, before a placed machine reports its own.
const PREVIEW_LEVEL := 0.6
const WATER_MATERIAL := "res://assets/materials/power/water.tres"

static var _shared_config: FarmConfig

var _visual_root: Node3D


static func get_config() -> FarmConfig:
	if _shared_config == null:
		_shared_config = load(FarmConfig.CONFIG_PATH) as FarmConfig
	return _shared_config


func _make_interactable() -> Interactable:
	var i := FarmInteractable.new()
	i.prompt_provider = get_interact_prompt
	return i


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	if world != null and world.wants_visuals():
		_visual_root = Node3D.new()
		_visual_root.name = "FarmVisuals"
		add_child(_visual_root)
		_build_visuals()
		set_process(true)
		var roots: Array[Node] = [_visual_root]
		DetailCulling.follow_preset(world, roots)
	_refresh_visuals()


## Prompt shown under the crosshair for `player`.
func get_interact_prompt(_player: Player) -> String:
	return "Open"


func _build_visuals() -> void:
	pass


func _refresh_visuals() -> void:
	pass


func _process(_delta: float) -> void:
	if _visual_root != null:
		_refresh_visuals()


## Server: is `key`'s player alive-near enough to touch this machine?
func _in_reach(key: String) -> bool:
	if world == null or world.players == null:
		return false
	var p := world.players.get_player_by_key(key)
	return p != null and p.global_position.distance_to(global_position) <= get_config().interact_reach


func _caller_key() -> String:
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = multiplayer.get_unique_id()
	return world.session.get_player_key(id)


func _param(name_: String, default_value: Variant) -> Variant:
	return machine_def.params.get(name_, default_value) if machine_def != null else default_value


func _local_player_held() -> String:
	var p := world.players.get_local_player() if world != null and world.players != null else null
	return p.held_item_id if p != null else ""


static func material(color: Color, rough: float = 0.8, metal: float = 0.0, emission: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func cyl(r_top: float, r_bottom: float, h: float, segments: int = 14) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bottom
	c.height = h
	c.radial_segments = segments
	c.rings = 1
	return c


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b
