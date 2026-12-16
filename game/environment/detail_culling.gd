class_name DetailCulling
extends RefCounted
## Size-based draw distances for small world decor (crash debris, cave crystals, scorch marks,
## scannable props, log pickups, creatures): each GeometryInstance3D stops drawing beyond
## `radius * GraphicsPresetData.detail_range_per_metre` (never closer than `detail_range_min`), so a
## pebble-sized prop disappears long before a hull section does. Objects whose range would pass
## `detail_range_max` are left unlimited. A preset with `detail_range_per_metre` 0 disables culling.
##
##   env.graphics_applied.connect(func(d: GraphicsPresetData) -> void: DetailCulling.apply(nodes, d))
##
## Nodes that already manage their own range (visibility_range_end set before the first call, e.g.
## MultiMesh flora) are left alone. The bounding radius is measured once and cached in metadata.

const RADIUS_META := &"detail_radius"
const SKIP_META := &"detail_skip"


## Client look: culls `roots` now (if a preset is applied) and again whenever the preset changes.
## No-op on sessions without visuals.
static func follow_preset(world: World, roots: Array[Node]) -> void:
	if world == null or world.environment == null or not world.wants_visuals():
		return
	connect_preset(world.environment, roots)


static func connect_preset(env: GameEnvironment, roots: Array[Node]) -> void:
	env.graphics_applied.connect(func(data: GraphicsPresetData) -> void: apply(roots, data))
	if env.graphics != null:
		apply(roots, env.graphics)


## Applies the preset's ranges to every GeometryInstance3D in `roots` (and below). Returns the
## largest draw distance given (0 when something stays unlimited or culling is off).
static func apply(roots: Array[Node], data: GraphicsPresetData) -> float:
	var furthest := 0.0
	var unlimited := false
	for node: Node in roots:
		if not is_instance_valid(node):
			continue
		var list: Array[Node] = node.find_children("*", "GeometryInstance3D", true, false)
		if node is GeometryInstance3D:
			list.append(node)
		for n: Node in list:
			var g := n as GeometryInstance3D
			var end := apply_one(g, data)
			if g.has_meta(SKIP_META):
				continue
			if end <= 0.0:
				unlimited = true
			furthest = maxf(furthest, end)
	return 0.0 if unlimited else furthest


## Sets and returns `g`'s draw distance (0 = unlimited). Skips nodes that manage their own range.
static func apply_one(g: GeometryInstance3D, data: GraphicsPresetData) -> float:
	if g.has_meta(SKIP_META):
		return g.visibility_range_end
	if not g.has_meta(RADIUS_META):
		if not g.is_inside_tree():
			return 0.0
		if g.visibility_range_end > 0.0:
			g.set_meta(SKIP_META, true)
			return g.visibility_range_end
		g.set_meta(RADIUS_META, bounding_radius(g))
	var end := range_for(float(g.get_meta(RADIUS_META)), data)
	g.visibility_range_end = end
	g.visibility_range_end_margin = end * data.flora_fade
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if end > 0.0 and data.flora_fade > 0.0 \
		else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	return end


## Draw distance for an object of bounding radius `radius` (0 = unlimited).
static func range_for(radius: float, data: GraphicsPresetData) -> float:
	if data == null or data.detail_range_per_metre <= 0.0:
		return 0.0
	var end := maxf(radius * data.detail_range_per_metre, data.detail_range_min)
	return 0.0 if end >= data.detail_range_max else end


## Half the diagonal of `g`'s world-space bounding box.
static func bounding_radius(g: GeometryInstance3D) -> float:
	var box := g.global_transform * g.get_aabb()
	return box.size.length() * 0.5
