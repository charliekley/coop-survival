class_name SideStoriesView
extends Node3D
## The two side stories in the world: solids and targets on every peer, the rest only with visuals. Holds no
## state of its own; `refresh()` makes it match SideStories.

## Id -> [site, position in the site frame, size] of everything to press E on.
const TARGETS: Dictionary = {
	"door": ["hide", Vector3(0, 1.1, 2.0), Vector3(1.7, 2.0, 0.3)],
	"keepsake": ["hide", KEEPSAKE_AT + Vector3(0, 0.2, 0), Vector3(0.7, 0.5, 0.6)],
	"case": ["case", Vector3(0, 0.4, 0), Vector3(1.1, 0.6, 0.8)],
}
## On the seat that is far too tall.
const KEEPSAKE_AT := Vector3(0.75, 0.86, -0.82)
const DOOR_AT := Vector3(0, 0, 2.0)
## The slab slides aside along the front wall.
const DOOR_SLIDE := 1.78
const DOOR_SPEED := 0.9
## The pod's door and seat, from the pod toward the hide: [part, metres out, metres aside, yaw].
const POD_PIECES: Array[Array] = [["PodDoor", 5.6, -1.5, 35.0], ["TailSeat", 7.4, 1.6, 160.0]]
## Where else they may lie when wreckage or a base is in the way (metres, outward side first).
const POD_SHIFTS: Array[Vector3] = [Vector3.ZERO, Vector3(1.6, 0, 0), Vector3(3.2, 0, 0), Vector3(-3.4, 0, 0), Vector3(-5.0, 0, 0)]
const POD_EDGE := 5.0
const SMALL_PROP := 0.4
const CAIRNS := 4
const CAIRN_ASIDE := 1.1
const WANDER := 0.14
const BOOT_STEP := 0.78
const PAW_STEP := 0.62
const FLAG_EVERY := 6.0
const FLAG_SIZE := 2.0
const BOOT_SIZE := 1.3
const FLAG_ASIDE := 0.9
const CLAMP_X := 0.62
const CLAMP_SWING := 62.0
const CLAMP_SPEED := 7.0
const LID_OPEN := 105.0
const LID_AT := Vector3(0, 0.56, -0.27)
const HOT := Color(1.0, 0.55, 0.25)
const COLD := Color(0.5, 0.75, 1.0)
const NEAR := 60.0
## Beds in the giant ribs and by the warm split: [metres aside, metres out, size].
const RIB_BEDS: Array[Vector3] = [Vector3(-1.0, 4.1, 1.7), Vector3(1.4, 3.7, 1.5), Vector3(0.5, 5.6, 1.1), Vector3(-0.6, -3.8, 1.6)]
## Grazers still come and go here: where their trail starts, seen like the beds.
const RIB_TRAIL := Vector2(-3.0, 19.0)
const SPLIT_BEDS: Array[Vector3] = [Vector3(-0.9, 2.3, 1.1), Vector3(0.8, 2.5, 0.95), Vector3(0.0, 3.3, 0.7)]
const TAPE_AT := Vector3(0.46, 1.12, 0.98)
const TAPE_HANG := -100.0
## The lit line from the monolith: first stud, last stud and spacing (m).
const STUD_FIRST := 15.0
const STUD_STOP := 34.0
const STUD_STEP := 6.5
const STUD_SIZE := 2.6
const STUD_BARE := 1.3
const TAPE_SIZE := 1.9
const CANDLE := Color(1.0, 0.76, 0.48)

var service: SideStories
var _root: Node3D
var _built := "{}"
var _door: Node3D
## Where to knock: gone once the way is open, or it would cover what lies behind it.
var _door_target: Node3D
var _lid: Node3D
var _clamps: Array[Node3D] = []
var _rails: Array[OmniLight3D] = []
var _open := false
var _tape: Node3D
var _studs: MultiMeshInstance3D


func setup(p_service: SideStories) -> void:
	service = p_service
	set_process(false)


static func target_position(s: SideStories, id: String) -> Vector3:
	var t: Array = TARGETS[id]
	return (s.sites[t[0]] as Transform3D) * (t[1] as Vector3)


func refresh() -> void:
	if service == null or service.world == null or not is_inside_tree():
		return
	var want := JSON.stringify(service.serialize()["sites"])
	if want != _built:
		_rebuild()
		_built = want
	_show_carrier()
	if _door_target != null:
		StorySites.set_present(_door_target, not service.hide_open)
	if _lid != null and service.case_open:
		_lid.rotation_degrees.x = -LID_OPEN
	# Built already open (a loaded save, a late joiner): no sliding.
	if _door != null and _door.has_meta("fresh"):
		_door.remove_meta("fresh")
		_door.position = _door_goal()


func _rebuild() -> void:
	var world := service.world
	var grass := world.environment.get_grass() if world.wants_visuals() else null
	if is_instance_valid(_root):
		if grass != null:
			for c: Vector3 in _root.get_meta("bare", []):
				grass.restore_spot(c.x, c.y)
		_root.name = "Gone"
		_root.queue_free()
	_door = null
	_door_target = null
	_tape = null
	_lid = null
	_clamps.clear()
	_rails.clear()
	_root = Node3D.new()
	_root.name = "Sites"
	add_child(_root)
	var bare: Array[Vector3] = []
	if service.sites.has("hide"):
		_build_passenger(bare)
	for id: String in ["hot", "cold"]:
		if service.sites.has(id):
			_build_trench(id, bare)
	if service.sites.has("case"):
		_build_case(bare)
	if world.wants_visuals():
		_lay_beds(StorySites.facing(world.environment.get_poi("fossil"), world.environment.get_poi("crash_site")), RIB_BEDS, bare)
		_lay_rib_trail()
	if service.sites.has("bed"):
		_build_split(bare)
	_root.set_meta("bare", bare)
	if world.wants_visuals():
		if grass != null:
			for c: Vector3 in bare:
				grass.clear_spot(c.x, c.y, c.z)
		DetailCulling.follow_preset(world, [_root] as Array[Node])
	set_process(world.wants_visuals() or _door != null)


# --- The first passenger ------------------------------------------------------------------------------------------

func _build_passenger(bare: Array[Vector3]) -> void:
	var world := service.world
	var site := service.sites["hide"]
	var pod := world.environment.get_poi("lost_pod")
	for e: Array in POD_PIECES:
		var frame := StorySites.facing(Vector3(pod.x, 0, pod.z), site.origin)
		var at := Vector3(e[2], 0, e[1])
		for shift: Vector3 in POD_SHIFTS:
			at = Vector3(e[2], 0, e[1]) + shift * signf(e[2])
			if not _taken(frame * at):
				break
		var spot := frame * at
		if _taken(spot):
			continue
		StorySites.prop(world, _root, frame, e[0], at, e[3])
		bare.append(Vector3(spot.x, spot.z, 1.2))
	var shell := StorySites.prop(world, _root, site, "HideShell", Vector3.ZERO, 0.0, true)
	bare.append(Vector3(site.origin.x, site.origin.z, 3.4))
	_door = StorySites.prop(world, _root, site, "HideDoor", DOOR_AT, 0.0, true)
	_door.set_meta("fresh", true)
	if world.wants_visuals():
		PropModel.add_part(shell, StorySites.MODEL, "HideInside", Vector3.ZERO, null, StorySites.SCORCH)
		StorySites.lamp(shell, Vector3(0, 1.0, -0.7), CANDLE, 1.5, 4.4, 16.0)
	StorySites.prop(world, _root, site, "Keepsake", KEEPSAKE_AT, 0.0, true)
	for id: String in ["door", "keepsake"]:
		var holder := Node3D.new()
		holder.transform = site
		_root.add_child(holder)
		var target := StorySites.target(holder, id, TARGETS[id][1], TARGETS[id][2], _prompt.bind(id), _on_use)
		target.name = "Interactable"
		if id == "door":
			_door_target = holder
	var path := _path(Vector3(pod.x, 0, pod.z), site.origin, POD_EDGE, 3.4, PAW_STEP)
	if path.size() < CAIRNS * 2:
		return
	StorySites.tracks(world, _root, "PrintPaw", path, 0.17)
	if world.wants_visuals():
		# The other one walked beside it, dragging a foot.
		StorySites.tracks(world, _root, "PrintDrag", _aside(path, 0.95), 0.16)
	for i in CAIRNS:
		var k := roundi((path.size() - 2) * (i + 0.6) / CAIRNS)
		var dir := (path[k + 1] - path[k]).normalized()
		var at := path[k] + Vector3(-dir.z, 0, dir.x) * CAIRN_ASIDE * (1.0 if i % 2 == 0 else -1.0)
		if _taken(at):
			continue
		StorySites.prop(world, _root, StorySites.facing(at, path[k]), "Cairn", Vector3.ZERO)
		bare.append(Vector3(at.x, at.z, 0.9))


# --- The trenches ---------------------------------------------------------------------------------------------------

func _build_trench(id: String, bare: Array[Vector3]) -> void:
	var world := service.world
	var site := service.sites[id]
	var hot := id == "hot"
	var trench := StorySites.prop(world, _root, site, "Trench", Vector3.ZERO)
	trench.basis = _lie(site)
	for z: float in [-2.0, 0.0, 2.0]:
		var c := site * Vector3(0, 0, z)
		bare.append(Vector3(c.x, c.z, 1.7))
	if not world.wants_visuals():
		return
	PropModel.add_part(trench, StorySites.MODEL, "RailHot" if hot else "RailCold", Vector3.ZERO, null, StorySites.SCORCH)
	var glow := StorySites.lamp(trench, Vector3(0, 0.35, 0), HOT if hot else COLD, 0.0, 3.4, 40.0)
	_rails.append(glow)
	if hot and service.sites.has("cold"):
		StorySites.tracks(world, _root, "PrintBoot", _path(site.origin, service.sites["cold"].origin, 3.2, 3.2, BOOT_STEP), 0.16, BOOT_SIZE)


func _build_case(bare: Array[Vector3]) -> void:
	var world := service.world
	var site := service.sites["case"]
	var from := service.sites["cold"].origin if service.sites.has("cold") else site.origin
	var case := StorySites.prop(world, _root, site, "Case", Vector3.ZERO)
	bare.append(Vector3(site.origin.x, site.origin.z, 1.6))
	StorySites.target(case, "case", TARGETS["case"][1], TARGETS["case"][2], _prompt.bind("case"), _on_use)
	if not world.wants_visuals():
		return
	_lid = Node3D.new()
	_lid.position = LID_AT
	case.add_child(_lid)
	PropModel.add_part(_lid, StorySites.MODEL, "CaseLid", Vector3.ZERO, null, StorySites.SCORCH)
	for side: float in [-1.0, 1.0]:
		var jaw := Node3D.new()
		jaw.position = Vector3(side * CLAMP_X, 0.18, 0)
		jaw.set_meta("side", side)
		case.add_child(jaw)
		var mesh := PropModel.add_part(jaw, StorySites.MODEL, "Clamp", Vector3.ZERO, null, StorySites.SCORCH)
		if mesh != null and side < 0.0:
			mesh.rotation.y = PI
		_clamps.append(jaw)
	var path := _path(from, site.origin, 3.4, 1.6, BOOT_STEP)
	StorySites.tracks(world, _root, "PrintBoot", path, 0.16, BOOT_SIZE)
	var every := roundi(FLAG_EVERY / BOOT_STEP)
	for k in range(every / 2, path.size() - 1, every):
		var dir := (path[k + 1] - path[k]).normalized()
		var at := path[k] + Vector3(-dir.z, 0, dir.x) * FLAG_ASIDE
		if _taken(at):
			continue
		StorySites.prop(world, _root, StorySites.facing(at, site.origin), "Flag", Vector3.ZERO).scale = Vector3.ONE * FLAG_SIZE


## A trench follows the slope under it.
func _lie(site: Transform3D) -> Basis:
	var n := FloraScatter.ground_normal(service.world.environment, site.origin.x, site.origin.z)
	var fwd := (site.basis.z - n * site.basis.z.dot(n)).normalized()
	return Basis(n.cross(fwd), n, fwd)


# --- Clues -----------------------------------------------------------------------------------------------------------------

func _lay_beds(site: Transform3D, beds: Array[Vector3], bare: Array[Vector3]) -> void:
	for b: Vector3 in beds:
		var bed := StorySites.prop(service.world, _root, site, "Bedding", Vector3(b.x, 0, b.y), b.x * 90.0)
		bed.scale = Vector3.ONE * b.z
		bare.append(Vector3(bed.position.x, bed.position.z, b.z))


func _lay_rib_trail() -> void:
	var env := service.world.environment
	var frame := StorySites.facing(env.get_poi("fossil"), env.get_poi("crash_site"))
	for lane: float in [-0.4, 0.4]:
		var path := _path(frame * Vector3(RIB_TRAIL.x + lane, 0, RIB_TRAIL.y), frame * Vector3(lane, 0, RIB_BEDS[2].y + 1.2), 0.0, 0.0, PAW_STEP)
		StorySites.tracks(service.world, _root, "PrintSix", path, 0.0, 1.35)


## Two leaning rocks over a warm gap. The tape on the pole flies straight up out of it.
func _build_split(bare: Array[Vector3]) -> void:
	var site := service.sites["bed"]
	var split := StorySites.prop(service.world, _root, site, "Split", Vector3.ZERO)
	bare.append(Vector3(site.origin.x, site.origin.z, 1.9))
	if not service.world.wants_visuals():
		return
	_lay_beds(site, SPLIT_BEDS, bare)
	_tape = Node3D.new()
	_tape.position = TAPE_AT
	_tape.scale = Vector3.ONE * TAPE_SIZE
	split.add_child(_tape)
	PropModel.add_part(_tape, StorySites.MODEL, "Tape", Vector3.ZERO, null, StorySites.SCORCH)


## Studs in the turf from the monolith toward the broken stern, lit once the stone has been read.
func _show_carrier() -> void:
	if not service.world.wants_visuals() or service.carrier == is_instance_valid(_studs):
		return
	if not service.carrier:
		_clear_studs(false)
		_studs.queue_free()
		_studs = null
		return
	var env := service.world.environment
	var mesh: Mesh = PropModel.load_meshes(StorySites.MODEL).get("Stud")
	var from := env.get_poi("monolith")
	var to := env.get_poi("aft_section")
	var dir := Vector3(to.x - from.x, 0, to.z - from.z)
	var length := dir.length() - STUD_STOP
	if mesh == null or length < STUD_FIRST:
		return
	dir = dir.normalized()
	var spots: Array[Transform3D] = []
	var d := STUD_FIRST
	while d < length:
		var at := from + dir * d
		at.y = env.get_height(at.x, at.z)
		if not _taken(at):
			var n := FloraScatter.ground_normal(env, at.x, at.z)
			var fwd := (dir - n * dir.dot(n)).normalized()
			spots.append(Transform3D(Basis(fwd.cross(n), n, -fwd).scaled_local(Vector3.ONE * STUD_SIZE), at))
		d += STUD_STEP
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
	_studs = MultiMeshInstance3D.new()
	_studs.name = "Carrier"
	_studs.multimesh = mm
	_studs.material_override = PropModel.material(StorySites.SCORCH)
	_studs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_studs)
	_clear_studs(true)


## The turf has burned back round every stud, or the grass would hide them.
func _clear_studs(on: bool) -> void:
	var grass := service.world.environment.get_grass()
	if grass == null or not is_instance_valid(_studs):
		return
	for i in _studs.multimesh.instance_count:
		var at := _studs.multimesh.get_instance_transform(i).origin
		if on:
			grass.clear_spot(at.x, at.z, STUD_BARE)
		else:
			grass.restore_spot(at.x, at.z)


## The warm draught keeps the tape up; when the pumps stop it hangs.
func _fly_tape(cam: Camera3D) -> void:
	if _tape == null or cam.global_position.distance_squared_to(_tape.global_position) > NEAR * NEAR:
		return
	var env := service.world.environment
	if env.heart_silent:
		_tape.rotation = Vector3(0, 0, deg_to_rad(TAPE_HANG))
		_tape.scale = Vector3.ONE * TAPE_SIZE
		return
	var t := env.get_world_clock()
	_tape.rotation = Vector3(0.10 * sin(t * 5.1), 0.35 * sin(t * 1.3), deg_to_rad(38.0) + 0.10 * sin(t * 7.3))


# --- Shared ------------------------------------------------------------------------------------------------------------

## Steps between two places, leaving `cut_a`/`cut_b` metres free at the ends, wandering a little.
static func _path(a: Vector3, b: Vector3, cut_a: float, cut_b: float, step: float) -> PackedVector3Array:
	var dir := Vector3(b.x - a.x, 0, b.z - a.z)
	var length := dir.length()
	var out := PackedVector3Array()
	if length <= cut_a + cut_b + step:
		return out
	dir /= length
	var side := Vector3(-dir.z, 0, dir.x)
	var span := length - cut_a - cut_b
	var d := 0.0
	while d <= span:
		out.append(a + dir * (cut_a + d) + side * sin(d / span * TAU) * span * WANDER * 0.5)
		d += step
	return out


static func _aside(path: PackedVector3Array, by: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in path.size() - 1:
		var dir := (path[i + 1] - path[i]).normalized()
		out.append(path[i] + Vector3(-dir.z, 0, dir.x) * by)
	return out


## Small props without a saved spot of their own stay away from scan wreckage and what players built.
func _taken(at: Vector3) -> bool:
	for c: Vector3 in StorySites.scan_circles(service.world.environment):
		if Vector2(c.x - at.x, c.y - at.z).length() < c.z:
			return true
	if StorySites.is_blocked(service.world, at.x, at.z, SMALL_PROP, 0.3, StorySites.LAYER_WORLD):
		return true
	var building := service.world.building
	if building == null:
		return false
	for id: int in building.get_pieces():
		var p := building.get_piece_transform(id).origin
		if Vector2(p.x - at.x, p.z - at.z).length_squared() < StorySites.PIECE_GAP * StorySites.PIECE_GAP:
			return true
	return false


func _prompt(player: Player, id: String) -> String:
	match id:
		"door":
			return "" if service.hide_open else "Knock"
		"keepsake":
			if not service.hide_open:
				return ""
			return "Empty" if player != null and service.taken.has(player.player_key) else "Take a blue braid"
		"case":
			if service.case_open:
				return ""
			return "Open the case" if service.clamps_open() else "Clamped shut"
	return ""


func _on_use(_player: Player, id: String) -> void:
	service.request_use(id)


func _door_goal() -> Vector3:
	var site := service.sites["hide"]
	return site * (DOOR_AT + Vector3(-DOOR_SLIDE if service.hide_open else 0.0, 0, 0))


func _process(delta: float) -> void:
	if _door != null and service.sites.has("hide"):
		var goal := _door_goal()
		if not _door.position.is_equal_approx(goal):
			_door.position = _door.position.move_toward(goal, DOOR_SPEED * delta)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_fly_tape(cam)
	if (_clamps.is_empty() and _rails.is_empty()) or cam.global_position.distance_squared_to(service.world.environment.get_poi("ore_field")) > pow(NEAR + service.config.case_distance + service.config.trench_ring.y, 2.0):
		return
	for l: OmniLight3D in _rails:
		l.light_energy = 1.6 * service.world.environment.pulse_strength_at(l.global_position)
	if _clamps.is_empty():
		return
	var open := service.clamps_open()
	if open != _open:
		_open = open
		if _clamps[0].global_position.distance_squared_to(cam.global_position) < NEAR * NEAR:
			Sfx.play_3d(self, "gather_metal", _clamps[0].global_position)
	for jaw: Node3D in _clamps:
		var want := deg_to_rad(-CLAMP_SWING if open else 0.0) * float(jaw.get_meta("side"))
		jaw.rotation.z = lerp_angle(jaw.rotation.z, want, minf(1.0, CLAMP_SPEED * delta))
