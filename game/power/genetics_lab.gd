class_name GeneticsLab
extends StationGeometry
## Studies plant samples and breeds seeds (see SeedGenes for how a seed carries its traits).
##
## Study: one plant sample tells the lab which trait that plant can teach. Cross: parent A is a seed,
## parent B a seed of the same crop or a studied sample; the seedlings all share one rolled result.
## Parents are only sampled and stay in the backpack, so a bad roll never costs a good line. What a job
## does use (growth medium, plant samples) sits in the lab's input buffer until the job finishes, so
## dismantling the lab or cancelling gives it back.
##
## State everyone sees is settings_text: {"studied": [sample ids], "job": {"kind", "a", "b"}, "last": id}.
## MachineDef.params: medium, seeds (per cross), study_time, samples {item: SeedGenes.Trait}.

## Local client: the host refused a request.
signal refused(reason: String)

const STUDY := "study"
const CROSS := "cross"
static var _body: ArrayMesh
static var _carousel: ArrayMesh

var _rng := RandomNumberGenerator.new()
var _cached_text := ""
var _cached_job: Dictionary = {}
var _wheel: MeshInstance3D
var _phase := 0.0


func _on_interacted(_player: Player) -> void:
	if world != null:
		world.inventory.request_open(get_output_inventory_id())
		world.request_ui("genetics", {"lab": entity_id})


# --- State --------------------------------------------------------------------------------------------

func get_job() -> Dictionary:
	var j: Variant = get_settings().get("job", {})
	return j if j is Dictionary else {}


func get_studied() -> Array:
	var s: Variant = get_settings().get("studied", [])
	return s if s is Array else []


func get_last_result() -> String:
	return str(get_settings().get("last", ""))


## The SeedGenes.Trait a plant sample teaches (-1 = not a sample).
func sample_trait(item_id: String) -> int:
	return int((machine_def.params["samples"] as Dictionary).get(item_id, -1)) if machine_def != null else -1


func medium() -> String:
	return str(machine_def.params["medium"])


func job_seconds(job: Dictionary) -> float:
	return float(machine_def.params["study_time"]) if job.get("kind", "") == STUDY else machine_def.work_time


## Items a job uses up, {item: count}.
func job_cost(job: Dictionary) -> Dictionary:
	if job.get("kind", "") == STUDY:
		return {str(job["a"]): 1}
	var cost := {medium(): 1}
	if sample_trait(str(job["b"])) >= 0:
		cost[str(job["b"])] = 1
	return cost


## Outcome table for crossing `a` with `b` ([] when they cannot be crossed). Same on every peer.
func odds_for(a: String, b: String) -> Array:
	if SeedGenes.crop_of(a) == null:
		return []
	var taught := sample_trait(b)
	if taught >= 0:
		return SeedGenes.sample_odds(a, taught)
	return SeedGenes.cross_odds(a, b) if SeedGenes.base_id(a) == SeedGenes.base_id(b) else []


## "" when `job` could start with what is in `pack`, else the reason. Shared by the screen and the host.
func problem_with(job: Dictionary, pack: Inventory) -> String:
	if pack == null:
		return "Unavailable"
	var a := str(job.get("a", ""))
	if job.get("kind", "") == STUDY:
		if sample_trait(a) < 0:
			return "Not a plant sample"
		if get_studied().has(a):
			return "Already studied"
	else:
		var b := str(job.get("b", ""))
		if SeedGenes.crop_of(a) == null:
			return "Choose a seed as parent A"
		if b == "":
			return "Choose parent B"
		if pack.count_of(a) < 1:
			return "Parent A is not in your backpack"
		var taught := sample_trait(b)
		if taught >= 0:
			if not get_studied().has(b):
				return "Study %s first" % Content.item_name(b)
			if SeedGenes.level(a, taught) >= SeedGenes.SAMPLE_CAP:
				return "Samples have nothing left to teach here: cross two seeds"
		elif SeedGenes.base_id(a) != SeedGenes.base_id(b):
			return "Seeds must be the same plant"
		elif pack.count_of(b) < 1:
			return "Parent B is not in your backpack"
	for id: String in job_cost(job):
		if pack.count_of(id) < 1:
			return "Needs 1 %s" % Content.item_name(id)
	return ""


# --- Requests (host) ----------------------------------------------------------------------------------

func server_configure(key: String, request: Dictionary) -> String:
	if not is_server():
		return "Lab unavailable"
	var peer := world.power.peer_for_key(key)
	if peer <= 0:
		return "Unknown operator"
	var refusal := _handle(key, request)
	if refusal != "":
		_refuse.rpc_id(peer, refusal)
	return ""


func _handle(key: String, request: Dictionary) -> String:
	if world.survival.is_dead(key):
		return "Lab unavailable"
	var pack := world.inventory.get_player_inventory(key)
	match request.get("action"):
		STUDY, CROSS:
			return _start(pack, request)
		"cancel":
			return _cancel(key)
		"collect":
			return _collect(key)
	return "Unknown operation"


func _start(pack: Inventory, request: Dictionary) -> String:
	var a: Variant = request.get("a", "")
	var b: Variant = request.get("b", "")
	if not a is String or not b is String:
		return "Unknown sample"
	if not powered:
		return "No power"
	if not get_job().is_empty():
		return "The lab is busy"
	var job := {"kind": str(request["action"]), "a": a, "b": b}
	var problem := problem_with(job, pack)
	if problem != "":
		return problem
	var feed := _inv(get_input_inventory_id())
	var cost := job_cost(job)
	if feed == null or not feed.can_add_all(cost):
		return "The lab's intake is full"
	pack.remove_all(cost)
	for id: String in cost:
		feed.add(id, int(cost[id]))
	world.inventory.server_changed(pack.inventory_id)
	world.inventory.server_changed(feed.inventory_id)
	progress = 0.0
	_update_state({"job": job})
	return ""


func _cancel(key: String) -> String:
	if get_job().is_empty():
		return ""
	var feed := _inv(get_input_inventory_id())
	if feed != null:
		var counts := feed.to_counts()
		feed.clear()
		world.inventory.server_changed(feed.inventory_id)
		for id: String in counts:
			world.inventory.server_give(key, id, int(counts[id]))
	progress = 0.0
	_update_state({"job": {}})
	return ""


func _collect(key: String) -> String:
	var out := _inv(get_output_inventory_id())
	if out == null:
		return "Lab unavailable"
	var full := false
	for i in out.size():
		var s := out.get_slot(i)
		if s.is_empty():
			continue
		var left := world.inventory.server_give(key, str(s["id"]), int(s["count"]), false)
		full = full or left > 0
		out.set_slot(i, str(s["id"]), left)
	world.inventory.server_changed(out.inventory_id)
	return "Backpack full" if full else ""


func _update_state(change: Dictionary) -> void:
	var state := get_settings()
	state.merge(change, true)
	_apply_settings(state)


## Saved settings come from a file: keep only what this version understands.
func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	var job := get_job()
	if job.is_empty():
		return
	var kind := str(job.get("kind", ""))
	var known := kind == STUDY and sample_trait(str(job.get("a", ""))) >= 0 \
		or kind == CROSS and not odds_for(str(job.get("a", "")), str(job.get("b", ""))).is_empty()
	if not known:
		progress = 0.0
		_update_state({"job": {}})


# --- Simulation (host) ----------------------------------------------------------------------------------

func link_input_for(_item_id: String) -> String:
	return ""


func pre_tick(_delta: float) -> void:
	_wants_power = true


func machine_tick(delta: float) -> void:
	if not powered:
		set_status("Requires %.0f W" % -machine_def.power)
		return
	var job := _job_cache()
	if job.is_empty():
		set_status("Ready for samples")
		return
	if progress < 1.0:
		progress = minf(1.0, progress + delta / maxf(0.1, job_seconds(job)))
	if progress < 1.0:
		set_status("Studying %s" % Content.item_name(str(job["a"])) if job["kind"] == STUDY else "Growing seedlings")
	elif _finish(job):
		progress = 0.0
	else:
		set_status("Collect the finished seeds")


## get_job() without parsing JSON every tick.
func _job_cache() -> Dictionary:
	if settings_text != _cached_text:
		_cached_text = settings_text
		_cached_job = get_job()
	return _cached_job


## False when the output has no room (the job waits). A job whose materials are gone is dropped.
func _finish(job: Dictionary) -> bool:
	var cost := job_cost(job)
	if job["kind"] == STUDY:
		if world.inventory.server_take(get_input_inventory_id(), cost):
			_update_state({"job": {}, "studied": get_studied() + [str(job["a"])]})
		else:
			_update_state({"job": {}})
		return true
	var out := _inv(get_output_inventory_id())
	var count := int(machine_def.params["seeds"])
	# Rolled only once there is room for any result, so waiting cannot re-roll it.
	if not out.is_slot_empty(0) and not out.is_slot_empty(1):
		return false
	if not world.inventory.server_take(get_input_inventory_id(), cost):
		_update_state({"job": {}})
		return true
	var got := SeedGenes.make_id(str(job["a"]), SeedGenes.roll(odds_for(str(job["a"]), str(job["b"])), _rng))
	out.add(got, count)
	world.inventory.server_changed(out.inventory_id)
	_update_state({"job": {}, "last": got})
	return true


@rpc("authority", "call_local", "reliable")
func _refuse(reason: String) -> void:
	refused.emit(reason)


# --- Model ------------------------------------------------------------------------------------------------

func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _body == null:
		_make_model()
	var housing := MeshInstance3D.new()
	housing.mesh = _body
	add_child(housing)
	_wheel = MeshInstance3D.new()
	_wheel.mesh = _carousel
	_wheel.position = Vector3(-.36, 1.0, .02)
	add_child(_wheel)
	set_process(true)


## The seedling carousel turns; faster and dipping under the needle while a job runs.
func _process(delta: float) -> void:
	if not powered or _wheel == null:
		return
	var dt := visual_step(delta)
	if dt <= 0.0:
		return
	var busy := progress > 0.0 and progress < 1.0
	_phase = fmod(_phase + dt * (1.6 if busy else .25), TAU)
	_wheel.rotation.y = _phase
	_wheel.position.y = 1.0 + (.018 * sin(_phase * 6.0) if busy else 0.0)


func _make_model() -> void:
	_begin()
	# Bench.
	_bar(Vector3(0, .07, 0), Vector3(1.66, .14, .92), FRAME)
	_bar(Vector3(0, .5, 0), Vector3(1.56, .74, .84), PORCELAIN)
	_bar(Vector3(0, .9, 0), Vector3(1.7, .08, .98), STEEL)
	_bar(Vector3(0, .17, .425), Vector3(1.5, .05, .02), SIGNAL)
	# Left doors, right seed drawers with labels.
	for i in 2:
		var x := -.56 + i * .4
		_bar(Vector3(x, .53, .43), Vector3(.37, .56, .03), PORCELAIN)
		_bar(Vector3(x, .53, .447), Vector3(.29, .47, .012), STEEL)
		_bar(Vector3(x + (.12 if i == 0 else -.12), .55, .46), Vector3(.03, .18, .025), FRAME)
	for row in 4:
		for i in 3:
			var at := Vector3(.21 + i * .215, .33 + row * .14, .43)
			_bar(at, Vector3(.2, .125, .03), STEEL if (row + i) % 2 else FRAME)
			_bar(at + Vector3(0, .025, .02), Vector3(.1, .035, .01), PORCELAIN)
			_bar(at + Vector3(0, -.03, .025), Vector3(.05, .015, .02), [MINT, LENS, SIGNAL][(row + i * 2) % 3])
	# Growth chamber: base ring, posts, lamp hood over the carousel.
	var c := Vector3(-.36, 0, .02)
	_disc(c + Vector3.UP * .965, .4, .06, FRAME)
	_disc(c + Vector3.UP * .975, .34, .06, STEEL)
	for i in 4:
		var yaw := PI * .25 + i * PI * .5
		_bar(c + Basis(Vector3.UP, yaw) * Vector3(0, 0, .37) + Vector3.UP * 1.33, Vector3(.04, .7, .04), PORCELAIN, 0.0)
	_disc(c + Vector3.UP * 1.72, .43, .1, PORCELAIN)
	_disc(c + Vector3.UP * 1.79, .3, .07, STEEL)
	_disc(c + Vector3.UP * 1.665, .36, .03, FRAME)
	_disc(c + Vector3.UP * 1.645, .27, .015, Color("ffe9b8"))
	_bar(c + Vector3(0, 1.72, .43), Vector3(.2, .05, .02), SIGNAL)
	# Needle arm that takes the cuttings.
	_disc(c + Vector3.UP * 1.5, .035, .3, STEEL)
	_disc(c + Vector3.UP * 1.34, .014, .1, LENS)
	# Sequencer: angled display on a tower with a sample tray and keys.
	_bar(Vector3(.45, 1.12, -.26), Vector3(.62, .4, .3), PORCELAIN)
	# Cutting ports and vents on the tower.
	for i in 3:
		_bar(Vector3(.22 + i * .13, 1.1, -.108), Vector3(.1, .13, .012), FRAME)
		_bar(Vector3(.22 + i * .13, 1.075, -.1), Vector3(.05, .05, .016), [MINT, LENS, SIGNAL][i])
	for i in 4:
		_bar(Vector3(.67, 1.04 + i * .035, -.106), Vector3(.12, .014, .012), STEEL)
	_bar(Vector3(.45, 1.5, -.27), Vector3(.76, .54, .14), FRAME)
	for side: float in [-1.0, 1.0]:
		_bar(Vector3(.45 + .39 * side, 1.5, -.24), Vector3(.05, .57, .22), PORCELAIN)
	_bar(Vector3(.45, 1.795, -.24), Vector3(.83, .045, .22), PORCELAIN)
	_bar(Vector3(.45, 1.5, -.195), Vector3(.7, .48, .012), Color("061d2b"))
	# Trait bars on screen, four rows of three pips, beside a ladder helix.
	for row in 4:
		_bar(Vector3(.23, 1.34 + row * .105, -.187), Vector3(.13, .02, .005), STEEL)
		for i in 3:
			_bar(Vector3(.355 + i * .075, 1.34 + row * .105, -.187), Vector3(.058, .05, .005), MINT if i <= (row * 5 + 1) % 3 else Color("123848"))
	for i in 9:
		var s := sin(i * .8) * .06
		_bar(Vector3(.68, 1.31 + i * .047, -.187), Vector3(absf(s) * 2.0 + .012, .008, .005), STEEL)
		_bar(Vector3(.68 + s, 1.31 + i * .047, -.185), Vector3(.02, .026, .005), LENS)
		_bar(Vector3(.68 - s, 1.31 + i * .047, -.185), Vector3(.02, .026, .005), SIGNAL)
	_bar(Vector3(.45, .955, .1), Vector3(.7, .035, .3), FRAME)
	for i in 5:
		var x := .19 + i * .13
		_disc(Vector3(x, .985, .06), .045, .03, STEEL)
		_disc(Vector3(x, 1.003, .06), .034, .02, [Color("7fd06a"), Color("67b8ff"), Color("c58ae8"), Color("83f0d4"), Color("d9b25a")][i])
		_bar(Vector3(x, .98, .19), Vector3(.09, .02, .05), SIGNAL if i == 4 else STEEL)
	_body = _end()
	_begin()
	_disc(Vector3.UP * .012, .3, .025, FRAME)
	_disc(Vector3.UP * .028, .27, .012, STEEL)
	for i in 6:
		var yaw := i * TAU / 6.0
		var at := Basis(Vector3.UP, yaw) * Vector3(0, 0, .19)
		_disc(at + Vector3.UP * .055, .05, .06, PORCELAIN)
		_disc(at + Vector3.UP * .087, .042, .01, Color("4a3524"))
		var tall := .09 + .035 * ((i * 2) % 3)
		var leaf: Color = [Color("6fc46a"), Color("57b6a4"), Color("8fce5a")][i % 3]
		_disc(at + Vector3.UP * (.09 + tall * .5), .007, tall, leaf.darkened(.2))
		for side: float in [-1.0, 1.0]:
			var turn := Basis(Vector3.UP, yaw + .6) * Basis(Vector3.BACK, .55 * side)
			var blade := SphereMesh.new()
			blade.radius = .5
			blade.height = 1.0
			blade.radial_segments = 8
			blade.rings = 4
			_part(blade, at + Vector3.UP * (.09 + tall) + turn * Vector3(.038 * side, 0, 0), leaf, turn * Basis.from_scale(Vector3(.085, .014, .042)))
	_carousel = _end()


func _disc(pos: Vector3, radius: float, height: float, tint: Color) -> void:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 20 if radius > .1 else 10
	m.rings = 1
	_part(m, pos, tint)


static func clear_cache() -> void:
	_body = null
	_carousel = null
