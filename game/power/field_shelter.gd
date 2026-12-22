class_name FieldShelter
extends StationGeometry
## The Expedition Kit, deployed: a folding hood with air, shelter from creatures and weather, a lamp, a
## locker and a small power feed. One deployment burns one charge (`params.lifetime` seconds; feeding other
## machines uses it faster), after which it is only a crate under a tarp. It never recharges in place, so it
## carries a trip and does not replace a base. Packing returns the kit, spent once the air came on, together
## with everything in the locker; it refuses when the packer has no room.
##
## Server state: `progress` = charge left (saved), `open_amount` = how far the hood is out (saved).
## Clients ask to pack through PowerService.request_configure (distance and sender are checked there).

const ACTION := "action"
const PACK := "pack"
const PIECE_ID := "field_shelter"
const PACK_TEXT := "Pack up"
## Radii (m, squared where compared) and heights of the breathable space under the hood.
const AIR_RADIUS := 2.05
const AIR_FLOOR := -0.6
const AIR_CEILING := 2.7
const CHARGE_STEP := 0.002
const HOOD_PANELS := 6
const HOOD_RADIUS := 2.3
const HOOD_HINGE := 0.15
const HOOD_BACK := 188.0
const HOOD_FRONT := 52.0
const HOOD_FOLDED := 170.0
const HOOD_SEGMENTS := 14
const HOOD_STEPS := 4
const FABRIC := Color("d9d3c2")
const FABRIC_DARK := Color("a9b3b0")
const HEM := Color("ff8a3c")
const GLOW_ON := Color("ffd9a0")
const GLOW_LOW := Color("ff6b2c")
const GLOW_OFF := Color("20282c")
const LAMP_RANGE := 5.5
const LAMP_ENERGY := 1.1
const LAMP_FADE := 40.0

static var _meshes: Dictionary = {}

var open_amount: float = 0.0
var _charge: float = 1.0
var _packing: String = ""
var _finishing: bool = false
var _warned: bool = false
var _shown: float = -1.0
var _was_live: bool = false
var _hood: MultiMeshInstance3D
var _mat_floor: MeshInstance3D
var _hem: MeshInstance3D
var _glow: StandardMaterial3D
var _lamp: OmniLight3D


func _sync_props() -> PackedStringArray:
	var props := SYNC_PROPS.duplicate()
	props.append("open_amount")
	return props


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	_build_visuals()
	_pose(1.0)   # what the placement ghost shows
	set_process(true)


func on_placed(p_world: World, p_entity_id: int) -> void:
	super.on_placed(p_world, p_entity_id)
	if machine_def == null:
		return
	if is_server():
		progress = 1.0
		_charge = 1.0
	if _hood != null and world.wants_visuals():
		_lamp = OmniLight3D.new()
		_lamp.name = "Lamp"
		_lamp.light_color = GLOW_ON
		_lamp.light_energy = 0.0
		_lamp.omni_range = LAMP_RANGE
		_lamp.shadow_enabled = false
		_lamp.distance_fade_enabled = true
		_lamp.distance_fade_begin = LAMP_FADE
		_lamp.position = Vector3(0, 1.75, -0.7)
		add_child(_lamp)


# --- What it does --------------------------------------------------------------------------------------

## Hood out and charge left: air, shelter, light and power are on. Every peer.
func is_live() -> bool:
	return open_amount >= 1.0 and progress > 0.0


## Under the hood, whether or not it still holds air.
func is_inside(pos: Vector3) -> bool:
	var local := to_local(pos)
	return Vector2(local.x, local.z).length_squared() <= AIR_RADIUS * AIR_RADIUS \
			and local.y >= AIR_FLOOR and local.y <= AIR_CEILING


func provides_air_at(pos: Vector3) -> bool:
	return is_live() and is_inside(pos)


func provides_shelter_at(pos: Vector3) -> bool:
	return is_live() and is_inside(pos)


func get_power_output() -> float:
	return machine_def.power if machine_def != null and is_live() else 0.0


func compute_powered(_network_satisfied: bool) -> bool:
	return is_live()


func get_seconds_left() -> float:
	return progress * _param("lifetime", 600.0)


func machine_tick(delta: float) -> void:
	if _packing != "":
		_fold(delta)
		return
	if open_amount < 1.0:
		open_amount = minf(1.0, open_amount + delta / _param("deploy_time", 2.6))
		set_status("Unfolding")
		return
	if _charge > 0.0:
		_charge = maxf(0.0, _charge - delta * (1.0 + _feed_share() * _param("feed_drain", 1.0)) / _param("lifetime", 600.0))
		# Replicated in steps: a value that changes every frame would be sent every frame.
		progress = 0.0 if _charge <= 0.0 else ceilf(_charge / CHARGE_STEP) * CHARGE_STEP
		if _charge <= 0.0:
			_tell_inside("Field shelter spent. The air is gone.")
		elif not _warned and get_seconds_left() <= _param("warn_at", 60.0):
			_warned = true
			_tell_inside("Field shelter: one minute of air left")
	var left := ceili(get_seconds_left())
	set_status("%d:%02d of air, light and power left" % [left / 60, left % 60] if left > 0 else "Spent. No air. Pack it up and recharge the kit.")


## How much of the emergency feed other machines draw (0..1).
func _feed_share() -> float:
	var stats := world.power.get_network_stats(self)
	if int(stats["machines"]) < 2 or machine_def.power <= 0.0:
		return 0.0
	var others := maxf(0.0, float(stats["produced"]) - output_now)
	return clampf((float(stats["consumed"]) - others) / machine_def.power, 0.0, 1.0)


func _tell_inside(text: String) -> void:
	for p: Player in world.players.get_all_players():
		if is_inside(p.global_position):
			world.building.server_notify(p.player_key, text)


func _param(id: String, fallback: float) -> float:
	return float(machine_def.params.get(id, fallback)) if machine_def != null else fallback


## Automation has no business with a tent.
func link_input_for(_item_id: String) -> String:
	return ""


# --- Packing up ----------------------------------------------------------------------------------------

## The machine screen's button for this machine (see MachineScreen).
func get_panel_action() -> Dictionary:
	var kit := Content.item_name(get_kit_item())
	return {"text": PACK_TEXT, "request": {ACTION: PACK}, "storage_label": "Locker",
		"hint": "Returns the locker's contents and: %s" % kit}


## The item a packer gets back: untouched kits come back whole, anything that made air comes back spent.
func get_kit_item() -> String:
	return "expedition_kit" if progress >= 1.0 else "expedition_kit_spent"


func server_configure(player_key: String, data: Dictionary) -> String:
	var action: Variant = data.get(ACTION, "")
	if not is_server() or not action is String or action != PACK:
		return "Nothing to configure"
	if _packing != "":
		return ""
	var problem := pack_problem(player_key)
	if problem != "":
		world.building.server_notify(player_key, problem)
		return ""
	_packing = player_key
	set_status("Folding")
	return ""


## Server: "" when `player_key` can take the kit and everything in the locker right now.
func pack_problem(player_key: String) -> String:
	var pack := world.inventory.get_player_inventory(player_key)
	var player := world.players.get_player_by_key(player_key)
	if pack == null or player == null or world.survival.is_dead(player_key):
		return "Nobody there to pack it"
	if player.global_position.distance_to(global_position) > world.power.config.configure_range:
		return "Stay close while it folds"
	return "" if pack.duplicate_inventory().can_add_all(_everything()) else "Make room in your backpack for the kit and the locker first"


## Locker contents plus the kit itself.
func _everything() -> Dictionary:
	var out: Dictionary = {}
	for id: String in get_inventory_ids():
		var inv := _inv(id)
		if inv != null:
			var counts := inv.to_counts()
			for item: String in counts:
				out[item] = int(out.get(item, 0)) + int(counts[item])
	var kit := get_kit_item()
	out[kit] = int(out.get(kit, 0)) + 1
	return out


func _fold(delta: float) -> void:
	if _finishing:
		return
	open_amount = maxf(0.0, open_amount - delta / _param("pack_time", 1.5))
	if open_amount <= 0.0:
		_finishing = true
		_finish_pack.call_deferred()   # removes this machine, so never from inside the power tick


## Server: the hood is folded. Everything is checked again: somebody may have filled the locker or the
## backpack meanwhile, or left. If it no longer fits the hood goes back up and nothing has moved.
func _finish_pack() -> void:
	_finishing = false
	var key := _packing
	_packing = ""
	if world == null or not is_server() or not is_inside_tree() or key == "":
		return
	var problem := pack_problem(key)
	if problem != "":
		world.building.server_notify(key, problem)
		return
	var haul := _everything()
	for id: String in get_inventory_ids():
		var inv := _inv(id)
		if inv != null:
			inv.clear()
	var building := world.building
	var inventory := world.inventory
	building.server_remove(entity_id)
	for item: String in haul:
		inventory.server_give(key, item, int(haul[item]))


func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["charge"] = _charge
	d["open"] = 1.0 if _packing != "" else open_amount
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	_charge = clampf(float(data.get("charge", data.get("progress", 1.0))), 0.0, 1.0)
	progress = clampf(progress, 0.0, 1.0)
	open_amount = clampf(float(data.get("open", 1.0)), 0.0, 1.0)
	_warned = get_seconds_left() <= _param("warn_at", 60.0)


# --- Looks ---------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null or machine_def == null:
		return
	var step := visual_step(delta)
	if step <= 0.0:
		return
	var live := is_live()
	if _shown < 0.0:
		_shown = open_amount   # joined or loaded: no unfolding for something that already stands
		_was_live = live
		_pose(_shown)
		_set_glow(live)
	if not is_equal_approx(_shown, open_amount):
		var pace := _param("deploy_time", 2.6) if open_amount > _shown else _param("pack_time", 1.5)
		_shown = move_toward(_shown, open_amount, step / pace)
		_pose(_shown)
	if live != _was_live:
		_was_live = live
		_set_glow(live)
		Sfx.play_3d(self, "drive_air_on" if live else "drive_air_off", global_position)
	elif live and get_seconds_left() <= _param("warn_at", 60.0):
		_set_glow(true)


func _set_glow(live: bool) -> void:
	var low := get_seconds_left() <= _param("warn_at", 60.0)
	var tint := (GLOW_LOW if low else GLOW_ON) if live else GLOW_OFF
	if _glow != null and _glow.albedo_color != tint:
		_glow.albedo_color = tint
		_glow.emission = tint
		_glow.emission_energy_multiplier = 1.0 if live else 0.0
	if _lamp != null:
		_lamp.light_color = tint
		_lamp.light_energy = LAMP_ENERGY * (0.55 if low else 1.0) if live else 0.0


## Hood out by `amount` (0 folded behind the console, 1 standing).
func _pose(amount: float) -> void:
	if _hood == null:
		return
	var ground := smoothstep(0.0, 0.35, amount)
	_mat_floor.scale = Vector3(lerpf(0.35, 1.0, ground), 1.0, lerpf(0.35, 1.0, ground))
	var lift := clampf((amount - 0.15) / 0.85, 0.0, 1.0)
	var swing := lift * lift * (3.0 - 2.0 * lift)
	swing += sin(lift * PI) * 0.05 * lift    # the cloth snaps a little past its stop
	var span := (HOOD_BACK - HOOD_FRONT) / HOOD_PANELS
	var front := 0.0
	for i in HOOD_PANELS:
		var opened := HOOD_BACK - span * float(i + 1)
		var folded := HOOD_FOLDED + 1.5 * float(HOOD_PANELS - i)
		var angle := deg_to_rad(lerpf(folded, opened, swing))
		var size := (1.0 - 0.006 * i) * lerpf(0.8, 1.0, ground)
		_hood.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.RIGHT, -angle).scaled(Vector3.ONE * size), Vector3.UP * HOOD_HINGE))
		front = angle
	_hem.transform = Transform3D(Basis(Vector3.RIGHT, -front).scaled(Vector3.ONE * lerpf(0.8, 0.975, ground)), Vector3.UP * HOOD_HINGE)


func _build_visuals() -> void:
	if _meshes.is_empty():
		_meshes = {"panel": _panel_mesh(), "hem": _hem_mesh(), "floor": _floor_mesh(), "hub": _hub_mesh(), "lights": _lights_mesh()}
	_glow = StandardMaterial3D.new()
	_glow.roughness = 0.4
	_glow.emission_enabled = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _meshes["panel"]
	mm.instance_count = HOOD_PANELS
	for i in HOOD_PANELS:
		mm.set_instance_color(i, HEM if i == HOOD_PANELS - 1 else (FABRIC if i % 2 == 0 else FABRIC_DARK))
	mm.custom_aabb = AABB(Vector3(-2.5, -0.3, -2.6), Vector3(5.0, 3.2, 5.2))
	_hood = MultiMeshInstance3D.new()
	_hood.name = "Hood"
	_hood.multimesh = mm
	add_child(_hood)
	_mat_floor = _mesh_node("Floor", _meshes["floor"])
	_mat_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_node("Hub", _meshes["hub"])
	_hem = _mesh_node("Hem", _meshes["hem"])
	_hem.material_override = _glow
	_hem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lights := _mesh_node("Lights", _meshes["lights"])
	lights.material_override = _glow
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_set_glow(false)


func _mesh_node(node_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	add_child(mi)
	return mi


## A point on the hood: `s` -1..1 from hinge to hinge, `angle` around the hinge axis from straight ahead.
static func _hood_point(s: float, angle: float, radius: float) -> Vector3:
	var around := radius * pow(maxf(0.0, 1.0 - s * s), 0.42)
	return Vector3(s * radius * 0.97, around * sin(angle), around * cos(angle))


## One gore of cloth between two ribs, with the rib along its leading edge. The cloth sags between ribs.
func _panel_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var span := deg_to_rad((HOOD_BACK - HOOD_FRONT) / HOOD_PANELS) * 1.04
	for a in HOOD_SEGMENTS:
		for b in HOOD_STEPS:
			var quad: Array[Vector3] = []
			var tones: Array[float] = []
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var s := sin((float(a + corner.x) / HOOD_SEGMENTS * 2.0 - 1.0) * PI * 0.5)
				var t := float(b + corner.y) / HOOD_STEPS
				var sag := sin(t * PI)
				quad.append(_hood_point(s, t * span, HOOD_RADIUS * (1.0 - 0.022 * sag)))
				tones.append(lerpf(1.0, 0.86, sag))
			for i: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(tones[i], tones[i], tones[i]))
				st.add_vertex(quad[i])
	st.index()
	st.generate_normals()
	var body := st.commit()
	# Ribs keep hard edges, so they are added after the cloth's normals exist.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(body, 0, Transform3D.IDENTITY)
	_arc(st, HOOD_RADIUS * 1.006, 0.03, FRAME.lightened(0.12))
	var cloth := StandardMaterial3D.new()
	cloth.vertex_color_use_as_albedo = true
	cloth.vertex_color_is_srgb = true
	cloth.roughness = 0.88
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(cloth)
	return st.commit()


func _hem_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_arc(st, HOOD_RADIUS, 0.016, Color.WHITE)
	return st.commit()


## A tube along the hood's outline at angle 0.
func _arc(st: SurfaceTool, radius: float, thickness: float, tint: Color) -> void:
	var box := BoxMesh.new()
	for a in HOOD_SEGMENTS:
		var from := _hood_point(sin((float(a) / HOOD_SEGMENTS * 2.0 - 1.0) * PI * 0.5), 0.0, radius)
		var to := _hood_point(sin((float(a + 1) / HOOD_SEGMENTS * 2.0 - 1.0) * PI * 0.5), 0.0, radius)
		var along := (to - from).normalized()
		box.size = Vector3(thickness, (to - from).length() + thickness * 0.4, thickness)
		var arrays := box.get_mesh_arrays()
		var turn := Basis(Quaternion(Vector3.UP, along))
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			st.set_color(tint)
			st.set_normal(turn * (arrays[Mesh.ARRAY_NORMAL][i] as Vector3))
			st.add_vertex((from + to) * 0.5 + turn * (arrays[Mesh.ARRAY_VERTEX][i] as Vector3))


func _floor_mesh() -> ArrayMesh:
	_begin()
	_drum(0.0, 2.12, 0.09, FRAME)
	_drum(0.035, 2.02, 0.05, Color("8d958f"))
	_drum(0.05, 1.5, 0.035, Color("767f7b"))
	for i in 6:
		_bar(Vector3(0, 0.075, 1.75), Vector3(0.09, 0.02, 0.42), STEEL, i * TAU / 6.0)
	_bar(Vector3(0, 0.075, 1.98), Vector3(1.5, 0.03, 0.09), SIGNAL)
	return _end()


## The console the hood unfolds from: the kit's own case, with bottle, locker and power socket.
func _hub_mesh() -> ArrayMesh:
	_begin()
	var across := Basis(Vector3.BACK, PI * 0.5)
	var case := CylinderMesh.new()
	case.top_radius = 0.34
	case.bottom_radius = 0.34
	case.height = 1.3
	case.radial_segments = 18
	case.rings = 1
	_part(case, Vector3(0, 0.42, -1.42), PORCELAIN, across)
	for side: float in [-1.0, 1.0]:
		var cap := CylinderMesh.new()
		cap.top_radius = 0.365
		cap.bottom_radius = 0.365
		cap.height = 0.12
		cap.radial_segments = 18
		cap.rings = 1
		_part(cap, Vector3(side * 0.7, 0.42, -1.42), SIGNAL, across)
		var hub := CylinderMesh.new()
		hub.top_radius = 0.17
		hub.bottom_radius = 0.17
		hub.height = 0.05
		hub.radial_segments = 12
		hub.rings = 1
		_part(hub, Vector3(side * 0.77, 0.42, -1.42), FRAME, across)
		_bar(Vector3(side * 0.42, 0.1, -1.42), Vector3(0.16, 0.16, 0.72), FRAME)
		# Hinge posts the ribs turn on.
		_bar(Vector3(side * 2.2, 0.12, 0), Vector3(0.12, 0.3, 0.26), STEEL)
		_bar(Vector3(side * 2.2, 0.24, 0), Vector3(0.16, 0.08, 0.16), SIGNAL)
	# Recessed readout and the power socket on the case.
	_bar(Vector3(-0.14, 0.5, -1.1), Vector3(0.62, 0.26, 0.06), FRAME)
	_bar(Vector3(0.4, 0.5, -1.1), Vector3(0.24, 0.26, 0.07), STEEL)
	_bar(Vector3(0.4, 0.5, -1.06), Vector3(0.13, 0.13, 0.03), FRAME)
	# Lamp stalk.
	_bar(Vector3(0, 1.22, -1.35), Vector3(0.045, 1.1, 0.045), STEEL)
	_bar(Vector3(0, 1.79, -1.04), Vector3(0.045, 0.045, 0.64), STEEL)
	_bar(Vector3(0, 1.76, -0.72), Vector3(0.34, 0.06, 0.2), FRAME)
	# Locker on the right, oxygen bottle on the left.
	_bar(Vector3(1.25, 0.32, -0.95), Vector3(0.62, 0.5, 0.52), PORCELAIN, 0.0)
	_bar(Vector3(1.25, 0.59, -0.95), Vector3(0.68, 0.06, 0.58), FRAME)
	_bar(Vector3(1.25, 0.36, -0.68), Vector3(0.4, 0.08, 0.03), SIGNAL)
	var bottle := CylinderMesh.new()
	bottle.top_radius = 0.17
	bottle.bottom_radius = 0.17
	bottle.height = 0.8
	bottle.radial_segments = 14
	bottle.rings = 1
	_part(bottle, Vector3(-1.2, 0.48, -1.0), PORCELAIN)
	bottle = bottle.duplicate() as CylinderMesh
	bottle.top_radius = 0.176
	bottle.bottom_radius = 0.176
	bottle.height = 0.1
	_part(bottle, Vector3(-1.2, 0.66, -1.0), SIGNAL)
	bottle = bottle.duplicate() as CylinderMesh
	bottle.top_radius = 0.06
	bottle.bottom_radius = 0.15
	bottle.height = 0.12
	_part(bottle, Vector3(-1.2, 0.94, -1.0), STEEL)
	_bar(Vector3(-0.9, 0.98, -1.12), Vector3(0.62, 0.04, 0.04), FRAME, 0.0)
	return _end()


func _lights_mesh() -> ArrayMesh:
	_begin()
	_bar(Vector3(0, 1.722, -0.72), Vector3(0.28, 0.02, 0.15), Color.WHITE)
	for i in 5:
		_bar(Vector3(-0.36 + i * 0.11, 0.5, -1.065), Vector3(0.075, 0.13, 0.015), Color.WHITE)
	_bar(Vector3(0.4, 0.5, -1.04), Vector3(0.05, 0.05, 0.012), Color.WHITE)
	return _end()


static func clear_cache() -> void:
	_meshes.clear()
