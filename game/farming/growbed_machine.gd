class_name GrowbedMachine
extends FarmMachine
## Growbed (no power): plant seeds, keep the bed watered and lit, harvest ripe crops. Small bed = 1 plot,
## large = params.plots (4). Growth only advances while the bed has water AND light (open sky in
## daylight, or a powered GrowLightMachine in range); fertilizer multiplies the speed for a while.
## Host simulates; clients see replicated plots_view (crop + stage per plot), water_pct, lit, fed.
## Use (press E): harvest ripe crops, else plant the held seed, else add held water / fertilizer.
## MachineDef.params: plots (int), capacity (water units).

const NO_PLOT := ""
const VIEW_SEP := "|"
const CROP_DIR := "res://assets/models/crops/"

## Replicated: per plot "<seed_item>|<stage>" ("" = free).
var plots_view: PackedStringArray = PackedStringArray()
var water_pct: int = 0
var lit: bool = false
var fed: bool = false

## Server state: one dict per plot, {"seed": String, "growth": 0..1} or {} when free.
var plots: Array[Dictionary] = []
var water: float = 0.0
var fert_left: float = 0.0
## Tests: force light on/off (null = measure).
var light_override: Variant = null

var _light_timer: float = 0.0
var _lit_now: bool = false
var _plot_nodes: Array[Node3D] = []
var _plot_shown: PackedStringArray = PackedStringArray()
var _water_mesh: MeshInstance3D
var _shown_pct: int = -1


func _sync_props() -> PackedStringArray:
	return SYNC_PROPS + PackedStringArray(["plots_view", "water_pct", "lit", "fed"])


func plot_count() -> int:
	return maxi(1, int(_param("plots", 1)))


func capacity() -> float:
	return maxf(1.0, float(_param("capacity", 60.0)))


func _ensure_plots() -> void:
	while plots.size() < plot_count():
		plots.append({})
	if plots_view.size() != plot_count():
		plots_view.resize(plot_count())
		for i in plot_count():
			if plots_view[i] == "":
				plots_view[i] = NO_PLOT


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	_ensure_plots()


# --- Save -------------------------------------------------------------------------------------------

func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["water"] = water
	d["fert_left"] = fert_left
	d["plots"] = plots.duplicate(true)
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	water = clampf(float(data.get("water", 0.0)), 0.0, capacity())
	fert_left = maxf(0.0, float(data.get("fert_left", 0.0)))
	plots.clear()
	for p: Variant in data.get("plots", []):
		var d := p as Dictionary
		if d.is_empty() or get_config().get_crop(str(d.get("seed", ""))) == null:
			plots.append({})
		else:
			plots.append({"seed": str(d["seed"]), "growth": clampf(float(d.get("growth", 0.0)), 0.0, 1.0)})
	_ensure_plots()
	_update_views()


# --- Simulation (server) ------------------------------------------------------------------------------

func _measure_light() -> bool:
	if light_override != null:
		return bool(light_override)
	for m: Machine in world.power.get_machines():
		if m is GrowLightMachine and (m as GrowLightMachine).lights(global_position):
			return true
	return sun_reaches()


## Daylight strength 0..1 (cosine around noon, cut by dust storms and local weather), like the solar panel.
func sun_strength() -> float:
	var t := world.time_service.get_time_of_day() - world.power.config.solar_peak_time
	return maxf(0.0, cos(t * TAU)) * world.time_service.get_solar_mult(global_position)


func sun_reaches() -> bool:
	if sun_strength() < get_config().min_sun:
		return false
	if not is_inside_tree():
		return true
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * get_config().sky_ray_height, LAYER_STRUCTURE)
	# Glass stays solid for characters. A second roof above it can still cast shade.
	var clear_panes: Array[RID] = []
	while true:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return true
		var tile := hit.collider as StructurePiece
		if tile == null or tile.kind != StructurePiece.Kind.SKYLIGHT:
			return false
		clear_panes.append(tile.get_rid())
		q.exclude = clear_panes
	return false


func is_ripe(plot: Dictionary) -> bool:
	return not plot.is_empty() and float(plot["growth"]) >= 1.0


func machine_tick(delta: float) -> void:
	_ensure_plots()
	_light_timer -= delta
	if _light_timer <= 0.0:
		_light_timer = get_config().light_check_interval
		_lit_now = _measure_light()
	var cfg := get_config()
	var growing := _lit_now and water > 0.0
	var mult := cfg.fertilizer_mult if fert_left > 0.0 else 1.0
	var active := 0
	var enduring := false
	var thirst := 0.0
	for plot: Dictionary in plots:
		if plot.is_empty() or is_ripe(plot):
			continue
		active += 1
		var genes := SeedGenes.levels(plot["seed"])
		# Hardy plants crawl on in a dark or dry bed; the others stop.
		var pace: float = 1.0 if growing else cfg.hardy_per_level * genes[SeedGenes.Trait.HARDY]
		if pace <= 0.0:
			continue
		enduring = enduring or not growing
		var crop := cfg.get_crop(plot["seed"])
		var speed: float = mult * pace * (1.0 + cfg.growth_per_level * genes[SeedGenes.Trait.GROWTH])
		plot["growth"] = minf(1.0, float(plot["growth"]) + delta * speed / maxf(1.0, crop.grow_seconds))
		thirst += pace * maxf(0.0, 1.0 - cfg.thrift_per_level * genes[SeedGenes.Trait.THRIFT])
	water = maxf(0.0, water - cfg.water_use_per_s * thirst * delta)
	if growing and active > 0:
		fert_left = maxf(0.0, fert_left - delta)
	lit = _lit_now
	_update_views()
	set_status(_status_line(active, enduring))


func _status_line(active: int, enduring: bool = false) -> String:
	var planted := 0
	var ripe := 0
	var best := 0.0
	for plot: Dictionary in plots:
		if plot.is_empty():
			continue
		planted += 1
		if is_ripe(plot):
			ripe += 1
		else:
			best = maxf(best, float(plot["growth"]))
	if planted == 0:
		return "Empty"
	if ripe > 0 and active == 0:
		return "Ripe: harvest"
	if enduring:
		return "Hardy: slow growth %d%% (%s)" % [roundi(best * PERCENT), "dry" if water <= 0.0 else "dark"]
	if water <= 0.0:
		return "Needs water"
	if not lit:
		return "Needs light"
	return "Growing %d%%%s" % [roundi(best * PERCENT), " (fertilized)" if fert_left > 0.0 else ""]


func _update_views() -> void:
	var cfg := get_config()
	water_pct = clampi(roundi(water / capacity() * PERCENT), 0, 100)
	fed = fert_left > 0.0
	var view := PackedStringArray()
	for plot: Dictionary in plots:
		if plot.is_empty():
			view.append(NO_PLOT)
		else:
			view.append("%s%s%d" % [plot["seed"], VIEW_SEP, cfg.ripe_stage() if is_ripe(plot) else mini(cfg.stage_for(float(plot["growth"])), cfg.ripe_stage() - 1)])
	if view != plots_view:
		plots_view = view


# --- Actions (server) ---------------------------------------------------------------------------------

func ripe_count() -> int:
	var n := 0
	for plot: Dictionary in plots:
		if is_ripe(plot):
			n += 1
	return n


func free_plot() -> int:
	for i in plots.size():
		if plots[i].is_empty():
			return i
	return -1


func request_use(held_item: String) -> void:
	_srv_use.rpc_id(1, held_item)


@rpc("any_peer", "call_local", "reliable")
func _srv_use(held_item: String) -> void:
	if not is_server():
		return
	server_use(_caller_key(), held_item)


## Server: harvest ripe crops, else apply the held item (seed / water / fertilizer). Returns whether
## anything happened.
func server_use(key: String, held_item: String) -> bool:
	if key == "" or not _in_reach(key):
		return false
	_ensure_plots()
	if ripe_count() > 0:
		return server_harvest(key)
	var inv := world.inventory.get_player_inventory(key)
	if inv == null or held_item == "" or inv.count_of(held_item) <= 0:
		return false
	var cfg := get_config()
	var done := false
	if cfg.get_crop(held_item) != null:
		var i := free_plot()
		if i >= 0:
			plots[i] = {"seed": held_item, "growth": 0.0}
			done = true
	elif cfg.bed_water_items.has(held_item):
		if water < capacity() - 0.5:
			water = minf(capacity(), water + float(cfg.bed_water_items[held_item]))
			done = true
	elif held_item == cfg.fertilizer_item:
		if fert_left <= 0.0 and _planted_count() > 0:
			fert_left = cfg.fertilizer_seconds
			done = true
	if done:
		inv.remove(held_item, 1)
		world.inventory.server_changed(inv.inventory_id)
		_update_views()
	return done


func _planted_count() -> int:
	var n := 0
	for plot: Dictionary in plots:
		if not plot.is_empty():
			n += 1
	return n


## Server: collect every ripe plot (crop + seeds back) and free the plots.
func server_harvest(key: String) -> bool:
	var got := false
	for i in plots.size():
		if not is_ripe(plots[i]):
			continue
		var planted := str(plots[i]["seed"])
		var crop := get_config().get_crop(planted)
		plots[i] = {}
		got = true
		if crop == null:
			continue
		if Content.has_item(crop.harvest_item):
			world.inventory.server_give(key, crop.harvest_item,
				crop.harvest_count + get_config().bonus_harvest(crop, SeedGenes.level(planted, SeedGenes.Trait.YIELD)))
		if crop.seed_return > 0:
			world.inventory.server_give(key, planted, crop.seed_return)
	if got:
		_update_views()
	return got


# --- Interaction (client) -------------------------------------------------------------------------------

func get_interact_prompt(_player: Player) -> String:
	var held := _local_player_held()
	var cfg := get_config()
	var ripe := 0
	var free := 0
	for v: String in plots_view:
		if v == NO_PLOT:
			free += 1
		elif int(v.get_slice(VIEW_SEP, 1)) >= cfg.ripe_stage():
			ripe += 1
	if ripe > 0:
		return "Harvest crops"
	if held != "" and cfg.get_crop(held) != null and free > 0:
		return "Plant %s" % Content.item_name(held)
	if cfg.bed_water_items.has(held) and water_pct < 99:
		return "Water the bed (%d%%)" % water_pct
	if held == cfg.fertilizer_item and not fed and free < plots_view.size():
		return "Fertilize"
	return "%s: %s (water %d%%)" % [machine_def.display_name if machine_def != null else "Growbed", status_text, water_pct]


func _on_interacted(_player: Player) -> void:
	if world != null:
		request_use(_local_player_held())


# --- Visuals --------------------------------------------------------------------------------------------

func _plot_offsets() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if plot_count() == 1:
		out.append(Vector3(0, 0.55, 0))
	else:
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				out.append(Vector3(0.55 * sx, 0.55, 0.55 * sz))
	return out


func _build_visuals() -> void:
	var large := plot_count() > 1
	var s := 2.2 if large else 1.2
	var wood := material(Color(0.5, 0.42, 0.34), 0.9)
	var soil := material(Color(0.2, 0.15, 0.12), 1.0)
	part(_visual_root, box(Vector3(s + 0.2, 0.5, s + 0.2)), wood, Vector3(0, 0.25, 0))
	part(_visual_root, box(Vector3(s, 0.08, s)), soil, Vector3(0, 0.5, 0))
	for sx: float in [-1.0, 1.0]:
		part(_visual_root, box(Vector3(0.1, 0.18, s + 0.2)), wood, Vector3((s * 0.5 + 0.05) * sx, 0.55, 0))
		part(_visual_root, box(Vector3(s + 0.2, 0.18, 0.1)), wood, Vector3(0, 0.55, (s * 0.5 + 0.05) * sx))
	_water_mesh = part(_visual_root, box(Vector3(0.08, 0.06, s * 0.8)), material(Color(0.25, 0.55, 1.0), 0.15, 0.0, 0.4, 0.85), Vector3(s * 0.5 + 0.14, 0.2, 0))
	for off: Vector3 in _plot_offsets():
		var n := Node3D.new()
		n.position = off + Vector3(0, 0.0, 0)
		_visual_root.add_child(n)
		_plot_nodes.append(n)
		_plot_shown.append("<unset>")


func _refresh_visuals() -> void:
	if water_pct != _shown_pct and _water_mesh != null:
		_shown_pct = water_pct
		var h := maxf(0.001, 0.4 * float(water_pct) / PERCENT)
		_water_mesh.visible = water_pct > 0
		_water_mesh.scale = Vector3(1, h / 0.06, 1)
		_water_mesh.position.y = 0.06 + h * 0.5
	for i in _plot_nodes.size():
		var v := plots_view[i] if i < plots_view.size() else NO_PLOT
		if v != _plot_shown[i]:
			_plot_shown[i] = v
			_rebuild_plot(_plot_nodes[i], v)


func _rebuild_plot(holder: Node3D, view: String) -> void:
	for c: Node in holder.get_children():
		c.queue_free()
	if view == NO_PLOT:
		return
	var cfg := get_config()
	var seed_item := view.get_slice(VIEW_SEP, 0)
	var crop := cfg.get_crop(seed_item)
	var stage := clampi(int(view.get_slice(VIEW_SEP, 1)), 0, cfg.ripe_stage())
	if crop == null:
		return
	var mesh := crop_mesh(crop, stage)
	if mesh == null:
		return
	var plant := MeshInstance3D.new()
	plant.name = "Plant"
	plant.mesh = mesh
	plant.material_override = _crop_material(crop)
	# Every plot stands turned and sized a little differently, the same on every peer.
	var rng := RandomNumberGenerator.new()
	rng.seed = entity_id * 31 + _plot_nodes.find(holder)
	plant.rotation.y = rng.randf() * TAU
	# Heavy-yield lines stand visibly bigger.
	var bulk := 1.0 + cfg.crop_yield_bulk * SeedGenes.level(seed_item, SeedGenes.Trait.YIELD)
	plant.scale = Vector3.ONE * bulk * rng.randf_range(cfg.crop_scale_range.x, cfg.crop_scale_range.y) \
		* (cfg.crop_scale_single if plot_count() == 1 else 1.0)
	holder.add_child(plant)


## The model of `crop` at `stage` (tools/blender/crops.py: S0 sown .. S3 ripe), null if it is missing.
## Loaded once and shared by every bed (PropModel's cache).
static func crop_mesh(crop: CropDef, stage: int) -> Mesh:
	return PropModel.load_meshes(CROP_DIR + crop.seed_item + ".glb").get("S%d" % stage) as Mesh


## The wild plant's own material, so a bed looks and glows at night like the plant it came from.
func _crop_material(crop: CropDef) -> Material:
	return world.gathering.model_material(crop.visual_node) if world != null and world.gathering != null else null
