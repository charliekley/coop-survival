class_name StorySites
extends RefCounted
## Shared kit of everything the story puts into the world after it was generated (AftermathService,
## WorldChanges, SideStories): finding a free spot, and building props with their solids and targets.
##
## Spots are looked for by the HOST only, after the terrain, the resource nodes and the saved base exist;
## the result is saved and replicated, so a spot never moves once something stands there. Terrain, nodes and
## flora are never touched: a spot that would cover one is not used.
## Props: tools/blender/story_props.py. The sizes in SOLIDS mirror it.

const MODEL := "res://assets/models/props/story_props.glb"
const SCORCH := 0.12
const LAYER_STRUCTURE := 4
const LAYER_INTERACTABLE := 8
const LAYER_WORLD := 1
## Part -> solid boxes [centre, size] in the part's own frame (+Z = front).
const SOLIDS: Dictionary = {
	"Slab": [[Vector3(0, 0.02, 0), Vector3(5.4, 0.56, 5.4)], [Vector3(0, 0.31, 0), Vector3(3.9, 0.06, 3.9)]],
	"Car": [[Vector3(0, 0.41, 0), Vector3(3.3, 0.14, 3.3)], [Vector3(0, 1.95, -1.55), Vector3(3.3, 3.1, 0.2)],
		[Vector3(-1.55, 1.95, 0), Vector3(0.2, 3.1, 3.3)], [Vector3(1.55, 1.95, 0), Vector3(0.2, 3.1, 3.3)],
		[Vector3(0, 3.62, 0), Vector3(3.4, 0.3, 3.4)]],
	"Shutter": [[Vector3(0, 1.85, 1.57), Vector3(2.9, 2.9, 0.14)]],
	"Bench": [[Vector3(0, 0.46, 0), Vector3(2.36, 0.92, 0.86)]],
	"Larder": [[Vector3(0, 0.72, 0), Vector3(1.45, 1.44, 0.5)]],
	"Tray": [[Vector3(0, 0.4, 0), Vector3(0.96, 0.8, 0.62)]],
	"Mast": [[Vector3(0, 1.5, 0), Vector3(0.2, 3.0, 0.2)]],
	"Tally": [[Vector3(0, 0.65, 0), Vector3(1.3, 1.3, 0.12)]],
	"Pipe": [[Vector3(0, 0.2, 0.2), Vector3(2.5, 0.5, 2.5)], [Vector3(0, 1.0, -1.35), Vector3(0.9, 2.0, 0.9)],
		[Vector3(1.95, 0.62, 0.25), Vector3(0.62, 1.24, 0.52)]],
	"Tank": [[Vector3(0, 1.35, 0), Vector3(0.8, 2.7, 0.8)]],
	"PodDoor": [[Vector3(0, 0.1, 0), Vector3(1.1, 0.24, 1.8)]],
	"TailSeat": [[Vector3(0, 0.35, 0), Vector3(0.66, 0.7, 0.6)]],
	"Cairn": [[Vector3(0, 0.35, 0), Vector3(0.6, 0.7, 0.56)]],
	"HideShell": [[Vector3(0, 1.2, -1.65), Vector3(4.6, 2.4, 0.62)], [Vector3(-2.0, 1.2, -0.05), Vector3(0.62, 2.4, 3.6)],
		[Vector3(2.0, 1.2, -0.05), Vector3(0.62, 2.4, 3.6)], [Vector3(-1.6, 1.2, 1.55), Vector3(1.3, 2.4, 0.62)],
		[Vector3(1.6, 1.2, 1.55), Vector3(1.3, 2.4, 0.62)], [Vector3(0, 2.5, -0.05), Vector3(4.6, 0.4, 4.0)],
		[Vector3(0, 0.02, -0.05), Vector3(4.0, 0.08, 3.1)]],
	"HideDoor": [[Vector3(0, 1.02, 0), Vector3(1.72, 2.06, 0.2)]],
	"Trench": [[Vector3(-0.85, 0.12, 0), Vector3(0.7, 0.36, 6.2)], [Vector3(0.85, 0.12, 0), Vector3(0.7, 0.36, 6.2)]],
	"Case": [[Vector3(0, 0.06, 0), Vector3(1.7, 0.24, 1.1)], [Vector3(0, 0.37, 0), Vector3(0.95, 0.4, 0.55)]],
	"Split": [[Vector3(-0.85, 0.45, -0.1), Vector3(1.3, 2.0, 2.0)], [Vector3(0.9, 0.35, 0), Vector3(1.4, 1.7, 1.8)]],
	"ScalePost": [[Vector3(0, 0.55, 0), Vector3(0.36, 1.1, 0.36)]],
}

# --- Finding a spot -----------------------------------------------------------------------------------
const DIRECTIONS := 24
const RING_STEP := 3.0
## Largest height difference (m) across the footprint, strict first; the last pass takes what there is.
const SPREADS: Array[float] = [0.45, 0.8, 1.3]
## Passes of `settle()`: (reach as a multiple of the ring's outer edge, share of the footprint free of plants).
const PASSES: Array[Vector2] = [Vector2(1.0, 1.0), Vector2(1.4, 1.0), Vector2(1.4, 0.72), Vector2(3.2, 1.0), Vector2(3.2, 0.72)]
## `is_blocked()`: everything but the targets of prompts; share of the footprint that has to be clear.
const SOLID_MASK := 0x7FFFFFFF & ~LAYER_INTERACTABLE
const BODY_SHARE := 0.9
const BODY_HEIGHT := 2.4
const GROUND_LIFT := 0.3
const NODE_GAP := 0.8
const FLORA_GAP := 0.25
const PIECE_GAP := 3.0
const POD_GAP := 9.0
const SCAN_GAP := 1.9
## Room to walk round a vehicle wreck.
const WRECK_ROOM := 1.2
const RIM_GAP := 24.0
## Creatures at least this big (body radius, m) are not to be boxed in where they lie.
const BIG_BODY := 3.0


## A free, fairly level spot for a footprint of `radius` between `ring.x` and `ring.y` metres of `near`.
## `avoid` = circles (x, z, radius) that are taken; `plant_share` = part of the radius that plants keep out of. The search starts in a direction picked by `salt` and the
## world seed. Vector3.INF when nothing fits. HOST only.
static func find(world: World, near: Vector3, ring: Vector2, radius: float, salt: int, avoid: Array[Vector3],
		plant_share := 1.0) -> Vector3:
	var taken := obstacles(world, near, ring.y + radius, avoid, radius * (1.0 - plant_share))
	var env := world.environment
	var half := env.get_world_size() * 0.5 - RIM_GAP - radius
	var first := posmod(hash([env.world_seed, salt]), DIRECTIONS)
	var tried: Dictionary[Vector2, float] = {}
	for spread: float in SPREADS:
		var r := ring.x
		while r <= ring.y:
			for i in DIRECTIONS:
				# Swing out to both sides of the first direction.
				var step := (i + 1) / 2 * (1 if i % 2 == 0 else -1)
				var a := TAU * float(first + step) / DIRECTIONS
				var x := near.x + cos(a) * r
				var z := near.z + sin(a) * r
				if tried.has(Vector2(x, z)):
					if tried[Vector2(x, z)] > spread:
						continue
				else:
					# Everything but the slope stays the same from pass to pass: look at each spot once.
					var usable := absf(x) <= half and absf(z) <= half and _free(taken, x, z, radius) and env.is_clear_for_decor(x, z, radius * 0.5)
					var steep := height_spread(world, x, z, radius) if usable else INF
					tried[Vector2(x, z)] = steep
					if steep > spread:
						continue
				if is_blocked(world, x, z, radius * BODY_SHARE, spread):
					continue
				return Vector3(x, world.get_height(x, z), z)
			r += RING_STEP
	return Vector3.INF


## `find()`, more and more tolerant when the ring is overgrown, steep or built over: a little further out, then
## with plants touching the footprint's rim, then much further out. INF only when the whole neighbourhood is
## taken. HOST only.
static func settle(world: World, near: Vector3, ring: Vector2, radius: float, salt: int, avoid: Array[Vector3]) -> Vector3:
	for p: Vector2 in PASSES:
		var at := find(world, near, Vector2(ring.x, ring.y * p.x), radius, salt, avoid, p.y)
		if at.is_finite():
			return at
	return Vector3.INF


static func _free(taken: Array[Vector3], x: float, z: float, radius: float) -> bool:
	for c: Vector3 in taken:
		var gap := c.z + radius
		if (c.x - x) * (c.x - x) + (c.y - z) * (c.y - z) < gap * gap:
			return false
	return true


## Something solid stands there that no list knows (lone boulders, trunks, parked vehicles, people). `rise` =
## how much the ground may stick up inside the circle.
static func is_blocked(world: World, x: float, z: float, radius: float, rise: float, mask := SOLID_MASK) -> bool:
	if not world.is_inside_tree():
		return false
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = BODY_HEIGHT
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = mask
	q.transform = Transform3D(Basis.IDENTITY, Vector3(x, world.get_height(x, z) + rise + GROUND_LIFT + BODY_HEIGHT * 0.5, z))
	return not world.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


static func height_spread(world: World, x: float, z: float, radius: float) -> float:
	var lo := world.get_height(x, z)
	var hi := lo
	for i in 12:
		var a := TAU * i / 12.0
		var h := world.get_height(x + cos(a) * radius * 0.8, z + sin(a) * radius * 0.8)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo


## Everything standing within `reach` of `near`, as circles (x, z, radius); plants shrunk by `plant_slack`.
static func obstacles(world: World, near: Vector3, reach: float, avoid: Array[Vector3], plant_slack := 0.0) -> Array[Vector3]:
	var out: Array[Vector3] = avoid.duplicate()
	var env := world.environment
	out.append_array(env.get_decor_exclusions())
	out.append_array(env.get_rock_zones())
	out.append(WreckInterior.node_keepout(env))
	out.append_array(scan_circles(env))
	for v: Vector3 in env.get_vent_sites():
		out.append(Vector3(v.x, v.z, 3.0))
	var pod := env.get_poi("pod")
	out.append(Vector3(pod.x, pod.z, POD_GAP))
	var limit := reach * reach
	for f: Vector3 in env.get_flora_bases():
		if Vector2(f.x - near.x, f.y - near.z).length_squared() < limit:
			out.append(Vector3(f.x, f.y, FLORA_GAP + minf(f.z, 1.0) - plant_slack))
	if world.gathering != null:
		for id: int in world.gathering.get_node_ids():
			var p := world.gathering.get_node_position(id)
			if Vector2(p.x - near.x, p.z - near.z).length_squared() < limit:
				out.append(Vector3(p.x, p.z, NODE_GAP))
	if world.building != null:
		for id: int in world.building.get_pieces():
			var p := world.building.get_piece_transform(id).origin
			if Vector2(p.x - near.x, p.z - near.z).length_squared() < limit * 1.5:
				out.append(Vector3(p.x, p.z, PIECE_GAP))
	if world.creatures != null:
		for c: Node3D in world.creatures.get_creature_nodes():
			var size := float((c as Creature).def.params.get("body_radius", 0.0))
			if size >= BIG_BODY:
				out.append(Vector3(c.position.x, c.position.z, size * 1.5))
	if world.story != null:
		for p: Vector3 in world.story.pickup_positions.values():
			out.append(Vector3(p.x, p.z, 1.5))
	return out


## Scan wreckage, as circles (x, z, radius).
static func scan_circles(env: GameEnvironment) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for entry: Dictionary in ScanProps.LAYOUT:
		var poi := env.get_poi(str(entry["poi"]))
		var off: Vector2 = entry["off"]
		var gap := SCAN_GAP
		var id := str(entry["id"])
		if VehicleWreck.has(id):
			var size: Vector3 = VehicleWreck.MODELS[id]["size"]
			gap = maxf(gap, Vector2(size.x, size.z).length() * 0.5 + WRECK_ROOM)
		out.append(Vector3(poi.x + off.x, poi.z + off.y, gap))
	return out


## Transform of a spot whose front (+Z) looks at `target`.
static func facing(at: Vector3, target: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, atan2(target.x - at.x, target.z - at.z)), at)


static func pack(t: Transform3D) -> Array:
	return [t.origin.x, t.origin.y, t.origin.z, t.basis.get_euler().y]


## The transform of a packed site (`null` unless it is four finite numbers).
static func unpack(v: Variant) -> Variant:
	if not v is Array or (v as Array).size() != 4:
		return null
	for n: Variant in v:
		if not (n is float or n is int) or not is_finite(float(n)):
			return null
	return Transform3D(Basis(Vector3.UP, float(v[3])), Vector3(float(v[0]), float(v[1]), float(v[2])))


# --- Building -------------------------------------------------------------------------------------------

## A holder for one prop at `local` of `site` (dropped onto the ground there unless `level`), with its solids.
## The mesh is only made when the world shows visuals.
static func prop(world: World, parent: Node3D, site: Transform3D, part: String, local: Vector3, yaw_deg := 0.0, level := false,
		solid := true) -> Node3D:
	var holder := Node3D.new()
	holder.name = part
	var at := site * local
	if not level:
		at.y = world.get_height(at.x, at.z) + local.y
	parent.add_child(holder)
	holder.transform = Transform3D(site.basis * Basis(Vector3.UP, deg_to_rad(yaw_deg)), at)
	if world.wants_visuals():
		PropModel.add_part(holder, MODEL, part, Vector3.ZERO, null, SCORCH)
	if solid and SOLIDS.has(part):
		var body := StaticBody3D.new()
		body.name = "Solid"
		body.collision_layer = LAYER_STRUCTURE
		body.collision_mask = 0
		for b: Array in SOLIDS[part]:
			_box(body, b[0], b[1])
		holder.add_child(body)
	return holder


static func _box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)


## Something to press E on: a box in `holder`'s frame. `prompt` gets the player and returns the text.
static func target(holder: Node3D, id: String, center: Vector3, size: Vector3, prompt: Callable, on_use: Callable, reach := 3.2) -> Interactable:
	var body := StaticBody3D.new()
	body.name = "Use_" + id
	body.collision_layer = LAYER_INTERACTABLE
	body.collision_mask = 0
	_box(body, center, size)
	holder.add_child(body)
	var inter := FarmInteractable.new()
	inter.name = "Interactable"
	inter.max_distance = reach
	inter.target_id = id
	inter.prompt_provider = prompt
	inter.interacted.connect(on_use.bind(id))
	body.add_child(inter)
	return inter


## A small warm or cool lamp: no shadow, gone at a distance.
static func lamp(holder: Node3D, at: Vector3, color: Color, energy: float, reach: float, fade := 34.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = fade
	l.distance_fade_length = 8.0
	holder.add_child(l)
	return l


## Turns a prop and everything solid or usable in it on or off.
static func set_present(holder: Node3D, on: bool) -> void:
	if not is_instance_valid(holder):
		return
	holder.visible = on
	for n: Node in holder.find_children("*", "StaticBody3D", true, false):
		var body := n as StaticBody3D
		if not body.has_meta("layer"):
			body.set_meta("layer", body.collision_layer)
		body.collision_layer = int(body.get_meta("layer")) if on else 0


## A line of tracks as one MultiMesh: `points` on the ground, every other print left and right of the line.
static func tracks(world: World, parent: Node3D, part: String, points: PackedVector3Array, half_gauge: float, size := 1.0) -> void:
	var mesh: Mesh = PropModel.load_meshes(MODEL).get(part) if world.wants_visuals() else null
	if mesh == null or points.size() < 2:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = points.size() - 1
	for i in points.size() - 1:
		var dir := (points[i + 1] - points[i]).normalized()
		var side := Vector3(-dir.z, 0, dir.x).normalized() * half_gauge * (1.0 if i % 2 == 0 else -1.0)
		var at := points[i] + side
		var n := FloraScatter.ground_normal(world.environment, at.x, at.z)
		at.y = world.get_height(at.x, at.z)
		var fwd := (dir - n * dir.dot(n)).normalized()
		# The model points along +Y in Blender = -Z here.
		mm.set_instance_transform(i, Transform3D(Basis(fwd.cross(n), n, -fwd).scaled_local(Vector3.ONE * size), at + n * 0.03))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Tracks"
	mmi.multimesh = mm
	mmi.material_override = PropModel.material(SCORCH)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 70.0
	parent.add_child(mmi)
