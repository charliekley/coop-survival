class_name FabricationPrint
extends Node3D
## The hologram a fabricator / workbench prints while crafting: a small model of the output item on the
## station's print bed, built up layer by layer over the craft time (shader with a rising cut plane and a
## glowing scanline), then solid, then a little pop when it is delivered. Purely visual: it mirrors
## `CraftingService.prints` (host and clients alike, late joiners included) and never touches game state.
## Created by FabricatorMachine; the parent station supplies `world` and `entity_id`.

const SHADER := preload("res://game/crafting/shaders/fabrication_print.gdshader")
const ICON_DIR := "res://assets/icons/items/%s.png"
## Largest dimension of the printed item (m).
const PRINT_SIZE := 0.42
## Item models that are long rather than tall are stood upright when their length beats their height by this.
const UPRIGHT_RATIO := 1.2
const SPIN_SPEED := 0.6
## Above this progress the item is shown solid (real materials) until it is delivered.
const SOLID_AT := 0.97
const POP_UP_SCALE := 1.18
const POP_TIME := 0.16
const SHRINK_TIME := 0.22
const CARD_ALPHA_CUT := 0.5

var _world: World
var _station_id: int = 0
var _recipe_id: String = ""
var _pivot: Node3D
var _meshes: Array[MeshInstance3D] = []
var _material: ShaderMaterial
var _height: float = PRINT_SIZE
var _solid: bool = false
var _popping: bool = false
var _active: bool = false


func _ready() -> void:
	visible = false
	if DisplayServer.get_name() == "headless":
		set_process(false)


func _process(delta: float) -> void:
	if _world == null:
		_try_bind()
		return
	if _popping:
		return
	var progress := _world.crafting.get_print_progress(_station_id)
	if progress < 0.0:
		return
	if not _active:
		_start(str(_world.crafting.prints[_station_id]["recipe"]))
	if _pivot != null:
		_pivot.rotate_y(SPIN_SPEED * delta)
	_material.set_shader_parameter("progress", progress)
	_material.set_shader_parameter("bed_inv", global_transform.affine_inverse())
	if progress >= SOLID_AT and not _solid:
		_set_solid(true)


func _try_bind() -> void:
	var station := get_parent() as Machine
	if station == null or station.world == null or station.world.crafting == null or station.entity_id <= 0:
		return
	_world = station.world
	_station_id = station.entity_id
	_world.crafting.print_finished.connect(_on_finished)
	_world.crafting.print_started.connect(_on_started)


func _on_started(station_id: int, recipe_id: String) -> void:
	if station_id == _station_id and not _popping:
		_start(recipe_id)


func _on_finished(station_id: int, _recipe_id: String) -> void:
	if station_id != _station_id or not _active:
		return
	_set_solid(true)
	_popping = true
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * POP_UP_SCALE, POP_TIME).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector3.ZERO, SHRINK_TIME).set_ease(Tween.EASE_IN)
	tw.tween_callback(_clear)


func _clear() -> void:
	_popping = false
	_active = false
	visible = false
	scale = Vector3.ONE
	if _pivot != null:
		_pivot.queue_free()
		_pivot = null
	_meshes.clear()


## Builds the item model (or an icon card) on the bed for `recipe_id`'s output.
func _start(recipe_id: String) -> void:
	if _pivot != null:
		_pivot.queue_free()
	_recipe_id = recipe_id
	_active = true
	_solid = false
	_meshes.clear()
	visible = true
	scale = Vector3.ONE
	var recipe := Content.get_recipe(recipe_id)
	var item_id := "" if recipe == null or recipe.outputs.is_empty() else str(recipe.outputs.keys()[0])
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var holder := Node3D.new()
	_pivot.add_child(holder)
	var def: ItemDef = Content.get_item(item_id) if Content.has_item(item_id) else null
	var model: Node3D = null
	var path := HeldItemModels.model_path(def)
	if path != "":
		model = (load(path) as PackedScene).instantiate() as Node3D
	var card := model == null
	if card:
		model = _make_card(item_id)
	holder.add_child(model)
	_fit(holder, model, card)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("base_y", 0.0)
	_material.set_shader_parameter("height", _height)
	if card:
		var tex := _icon(item_id)
		_material.set_shader_parameter("card_tex", tex)
		_material.set_shader_parameter("use_card", 1.0 if tex != null else 0.0)
	_collect(model)
	_set_solid(false)
	_apply_materials()


func _collect(n: Node) -> void:
	var mi := n as MeshInstance3D
	if mi != null:
		_meshes.append(mi)
	for c: Node in n.get_children():
		_collect(c)


func _apply_materials() -> void:
	for mi: MeshInstance3D in _meshes:
		mi.material_override = _material if not _solid else null


func _set_solid(on: bool) -> void:
	_solid = on
	_apply_materials()


## Scales and positions the model so it stands on the bed (bed space y = 0), centred, PRINT_SIZE big.
func _fit(holder: Node3D, model: Node3D, card: bool) -> void:
	var box := _aabb(model, Transform3D.IDENTITY)
	if not card and box.size.z > box.size.y * UPRIGHT_RATIO and box.size.z >= box.size.x:
		holder.rotation.x = PI * 0.5
	var rot := Transform3D(Basis.from_euler(holder.rotation), Vector3.ZERO)
	var rb := rot * box
	var longest := maxf(rb.size.x, maxf(rb.size.y, rb.size.z))
	var k := PRINT_SIZE / maxf(longest, 0.001)
	holder.scale = Vector3.ONE * k
	var c := rb.get_center()
	holder.position = Vector3(-c.x * k, -rb.position.y * k, -c.z * k)
	_height = rb.size.y * k


func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var mi := n as MeshInstance3D
	var here := xf
	if n is Node3D:
		here = xf * (n as Node3D).transform
	if mi != null and mi.mesh != null:
		out = here * mi.mesh.get_aabb()
		first = false
	for c: Node in n.get_children():
		var sub := _aabb(c, here)
		if sub.size == Vector3.ZERO and sub.position == Vector3.ZERO:
			continue
		out = sub if first else out.merge(sub)
		first = false
	return out


func _make_card(item_id: String) -> Node3D:
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	quad.mesh = mesh
	quad.position = Vector3(0, 0.5, 0)
	var holder := Node3D.new()
	holder.add_child(quad)
	return holder


func _icon(item_id: String) -> Texture2D:
	var path := ICON_DIR % item_id
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
