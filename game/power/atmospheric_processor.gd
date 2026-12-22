class_name AtmosphericProcessor
extends StationGeometry
## Draws one gas out of the local air into empty canisters. Where it stands decides which gas and how
## fast; a dust storm rams extra air through the intake; a roof over it stops it.
##
## MachineDef.params: canister (empty item), biomes {biome id: [filled item, rate]}, vent [filled item,
## rate] within vent_radius of a thermal vent, storm_mult. Rate 1.0 = one canister per work_time seconds.

const SKY_RAY := 40.0
const CHECK_S := 1.0
const TOP_Y := 2.35
static var _hull: ArrayMesh
static var _fan: ArrayMesh

## Replicated: what the intake breathes ("" = nothing) and how fast (percent of the rated speed).
var gas_item: String = ""
var rate_pct: int = 0
## Replicated: something solid is right above the intake.
var covered: bool = false

var _check := 0.0
var _has_can := false
var _has_room := false
var _rotor: MeshInstance3D
var _speed := 0.0


func _sync_props() -> PackedStringArray:
	return SYNC_PROPS + PackedStringArray(["gas_item", "rate_pct", "covered"])


## {"gas": filled canister id, "base": rate from the place, "storm": multiplier, "rate": base * storm,
## "vent": bool, "biome": id} for a machine of `def` standing at `pos`. Works on every peer.
static func sample_air(world: World, def: MachineDef, pos: Vector3) -> Dictionary:
	var biome := world.environment.get_biome_id(pos.x, pos.z)
	var vent := MachinePlacement.is_on_vent(world, pos, float(def.params.get("gas_vent_radius", 0.0)))
	var source: Array = def.params["vent"] if vent else (def.params["biomes"] as Dictionary).get(biome, ["", 0.0])
	var storm := float(def.params.get("storm_mult", 1.0)) if world.time_service.is_storm() else 1.0
	return {"gas": str(source[0]), "base": float(source[1]), "storm": storm, "rate": float(source[1]) * storm,
		"vent": vent, "biome": biome}


## "Argon 45%" for the placement line ("" when `def` is not an air intake).
static func placement_hint(world: World, def: MachineDef, pos: Vector3) -> String:
	if def == null or def.behaviour != "atmospheric_processor":
		return ""
	var air := sample_air(world, def, pos)
	return "Intake here: %s %d%%" % [gas_name(str(air["gas"])), roundi(float(air["rate"]) * PERCENT)]


## "Argon Canister" -> "Argon".
static func gas_name(item_id: String) -> String:
	return Content.item_name(item_id).trim_suffix(" Canister") if item_id != "" else "No usable gas"


func is_transfer_source() -> bool:
	return true


## Only empty canisters go in.
func link_input_for(item_id: String) -> String:
	return super.link_input_for(item_id) if machine_def != null and item_id == str(machine_def.params["canister"]) else ""


func pre_tick(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = CHECK_S
		var air := sample_air(world, machine_def, global_position)
		gas_item = str(air["gas"])
		covered = not _sky_is_clear()
		rate_pct = 0 if covered else roundi(float(air["rate"]) * PERCENT)
	var feed := _inv(get_input_inventory_id())
	var out := _inv(get_output_inventory_id())
	_has_can = feed != null and feed.count_of(str(machine_def.params["canister"])) > 0
	_has_room = out != null and gas_item != "" and out.space_for(gas_item) > 0
	_wants_power = _has_can and _has_room and rate_pct > 0


func _sky_is_clear() -> bool:
	if not is_inside_tree():
		return true
	var from := global_position + Vector3.UP * TOP_Y
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * SKY_RAY, LAYER_STRUCTURE, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Seconds one canister takes at the current rate.
func seconds_per_canister() -> float:
	return machine_def.work_time * PERCENT / rate_pct if rate_pct > 0 else INF


func machine_tick(delta: float) -> void:
	if covered:
		set_status("Intake covered: needs open sky")
	elif rate_pct <= 0:
		set_status("No usable gas in this air")
	elif not _has_can:
		set_status("Insert empty canisters")
	elif not _has_room:
		set_status("Output full")
	elif not powered:
		set_status("No power")
	else:
		progress += delta / seconds_per_canister()
		if progress >= 1.0:
			progress = 0.0
			_fill()
		# Five-second steps: the line replicates on change, and nobody reads single seconds.
		var left := ceili((1.0 - progress) * seconds_per_canister() / 5.0) * 5
		set_status("%s at %d%%   ·   next canister in %d:%02d" % [gas_name(gas_item), rate_pct, left / 60, left % 60])
	_auto_transfer(delta)


func _fill() -> void:
	var out := _inv(get_output_inventory_id())
	if out == null or out.space_for(gas_item) <= 0:
		return
	if world.inventory.server_take(get_input_inventory_id(), {str(machine_def.params["canister"]): 1}):
		out.add(gas_item, 1)
		world.inventory.server_changed(out.inventory_id)


## Machine screen: why the rate is what it is (computed locally on every peer).
func get_detail_text() -> String:
	if world == null or machine_def == null:
		return ""
	var air := sample_air(world, machine_def, global_position)
	var place := "Thermal vent" if air["vent"] else BiomeMap.NAMES[maxi(0, BiomeMap.IDS.find(str(air["biome"])))]
	var parts := PackedStringArray(["%s: %s %d%%" % [place, gas_name(str(air["gas"])), roundi(float(air["base"]) * PERCENT)]])
	parts.append("Dust storm x%.0f" % float(air["storm"]) if float(air["storm"]) > 1.0 else "Calm air (a dust storm doubles it)")
	if covered:
		parts.append("Intake covered")
	elif rate_pct > 0:
		parts.append("One canister every %d s" % roundi(seconds_per_canister()))
	return "   ·   ".join(parts)


# --- Model ------------------------------------------------------------------------------------------

func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _hull == null:
		_make_model()
	var body := MeshInstance3D.new()
	body.mesh = _hull
	add_child(body)
	_rotor = MeshInstance3D.new()
	_rotor.mesh = _fan
	_rotor.position.y = 2.0
	add_child(_rotor)
	set_process(true)


## The fan follows the real intake: a storm visibly spins it up, a covered or idle one coasts to a stop.
func _process(delta: float) -> void:
	if _rotor == null:
		return
	var dt := visual_step(delta)
	if dt <= 0.0:
		return
	var target := 1.2 + rate_pct / PERCENT * 5.0 if powered and demand_now > 0.0 else 0.0
	_speed = move_toward(_speed, target, dt * 2.5)
	if _speed > 0.0:
		_rotor.rotation.y = fmod(_rotor.rotation.y + _speed * dt, TAU)


func _make_model() -> void:
	_begin()
	_bar(Vector3(0, .07, 0), Vector3(1.5, .14, 1.3), FRAME)
	_bar(Vector3(0, .17, 0), Vector3(1.38, .07, 1.18), STEEL)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_bar(Vector3(.66 * sx, .1, .56 * sz), Vector3(.2, .2, .2), PORCELAIN)
			_bar(Vector3(.66 * sx, .215, .56 * sz), Vector3(.08, .04, .08), STEEL)
	# Pressure column: ribbed separator with a lit sight glass.
	_drum(.55, .43, .7, PORCELAIN, .94)
	for i in 4:
		_drum(.3 + i * .17, .452, .035, STEEL)
	_drum(.96, .42, .13, FRAME, .82)
	_drum(1.2, .24, .38, STEEL)
	for i in 6:
		_bar(Vector3(0, 1.2, .245), Vector3(.05, .36, .04), FRAME, i * TAU / 6.0)
	_drum(1.05, .27, .035, SIGNAL)
	# Intake cowl: open bell with louvres and a safety lip.
	_drum(1.47, .33, .18, PORCELAIN, 1.7)
	for i in 16:
		var yaw := i * TAU / 16.0
		_bar(Vector3(0, 1.78, .585), Vector3(.075, .46, .05), PORCELAIN if i % 4 else SIGNAL, yaw)
		_bar(Vector3(0, 1.66, .555), Vector3(.2, .03, .06), STEEL, yaw)
		_bar(Vector3(0, 1.85, .555), Vector3(.2, .03, .06), STEEL, yaw)
	_drum(1.62, .55, .05, FRAME)
	_ring(2.04, .52, .64, .09, PORCELAIN)
	_ring(2.095, .5, .56, .03, SIGNAL)
	# Canister bay at the front: three bottles in a cradle.
	_bar(Vector3(0, .62, .5), Vector3(.86, .78, .16), FRAME)
	_bar(Vector3(0, .26, .59), Vector3(.86, .06, .2), PORCELAIN)
	for i in 3:
		var x := (i - 1) * .26
		_bottle(Vector3(x, .3, .6), [Color("9fd6ff"), Color("9be08a"), Color("ff9a55")][i])
		_bar(Vector3(x, .99, .59), Vector3(.17, .05, .12), STEEL)
		_bar(Vector3(x, 1.03, .585), Vector3(.05, .025, .02), MINT if i != 1 else SIGNAL)
	_bar(Vector3(0, .64, .705), Vector3(.84, .035, .025), SIGNAL)
	# Control box on the right, coolant fins on the left.
	_bar(Vector3(.52, .62, .02), Vector3(.22, .62, .44), PORCELAIN)
	_bar(Vector3(.636, .72, .02), Vector3(.012, .27, .32), FRAME)
	for i in 4:
		_bar(Vector3(.645, .63 + i * .055, .02 - .02 * i), Vector3(.008, .022, .25 - .05 * i), LENS if i % 2 else MINT)
	_bar(Vector3(.636, .42, .02), Vector3(.012, .06, .32), SIGNAL)
	for i in 8:
		_bar(Vector3(-.53, .34 + i * .075, 0), Vector3(.22, .024, .5), STEEL if i % 2 else FRAME)
	_bar(Vector3(-.655, .6, 0), Vector3(.02, .62, .07), PORCELAIN)
	_hull = _end()
	_begin()
	_drum(-.1, .1, .3, FRAME)
	_drum(.075, .115, .07, SIGNAL, .5)
	for i in 7:
		var yaw := i * TAU / 7.0
		var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, .5)
		var blade := BoxMesh.new()
		blade.size = Vector3(.17, .018, .39)
		_part(blade, Basis(Vector3.UP, yaw) * Vector3(0, -.02, .29), STEEL if i else MINT, turn)
	_fan = _end()


func _bottle(foot: Vector3, tint: Color) -> void:
	var m := CylinderMesh.new()
	m.radial_segments = 12
	m.rings = 1
	m.top_radius = .085
	m.bottom_radius = .085
	m.height = .44
	_part(m, foot + Vector3.UP * .22, PORCELAIN)
	m.top_radius = .089
	m.bottom_radius = .089
	m.height = .12
	_part(m, foot + Vector3.UP * .25, tint)
	m.top_radius = .035
	m.bottom_radius = .085
	m.height = .08
	_part(m, foot + Vector3.UP * .48, PORCELAIN)
	m.top_radius = .032
	m.bottom_radius = .032
	m.height = .1
	_part(m, foot + Vector3.UP * .56, STEEL)


## Flat annulus with thickness (an open lip the fan shows through).
func _ring(y: float, inner: float, outer: float, height: float, tint: Color) -> void:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 24
	m.ring_segments = 6
	var squash := Basis.from_scale(Vector3(1, height / (outer - inner), 1))
	_part(m, Vector3.UP * y, tint, squash)


static func clear_cache() -> void:
	_hull = null
	_fan = null
