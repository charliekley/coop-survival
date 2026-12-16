class_name ResearchTerminal
extends StationGeometry

const SAMPLES := {
	"bp_shell_filter": "chitin_shard",
	"bp_spore_patch": "spore_sac",
	"bp_lumen_resin": "lumen_cap",
}
static var _frame: ArrayMesh
static var _scanner: ArrayMesh
var _ring: MeshInstance3D
var _phase := 0.0


func _on_interacted(_player: Player) -> void:
	if world != null:
		world.request_ui("research", {"terminal": entity_id})


func pre_tick(_delta: float) -> void:
	_wants_power = true


func machine_tick(_delta: float) -> void:
	set_status("Ready for samples" if powered else "Requires 10 W")


func server_configure(key: String, request: Dictionary) -> String:
	# PowerService checks sender and distance before dispatching.
	var bp := str(request.get("study", ""))
	if not is_server() or not powered or not SAMPLES.has(bp) or not Content.has_blueprint(bp):
		return "Study unavailable"
	if world.survival.is_dead(key) or world.unlocks.is_blueprint_unlocked(key, bp):
		return "Study closed"
	var sample: String = SAMPLES[bp]
	if not world.inventory.server_take(InventoryService.player_inv_id(key), {sample: 1}):
		return "Sample missing"
	if not world.unlocks.server_unlock(key, bp):
		world.inventory.server_give(key, sample, 1)
		return "Study closed"
	return ""


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _frame == null:
		_make_model()
	var housing := MeshInstance3D.new()
	housing.mesh = _frame
	add_child(housing)
	_ring = MeshInstance3D.new()
	_ring.mesh = _scanner
	_ring.position.y = 1.18
	add_child(_ring)
	set_process(true)


func _process(delta: float) -> void:
	if _light_state != int(powered):
		_light_state = int(powered)
		_update_hum()
	if not powered:
		return
	delta = visual_step(delta)
	if delta <= 0.0:
		return
	_phase = fmod(_phase + delta * 1.8, TAU)
	_ring.position.y = 1.18 + .25 * sin(_phase)
	_ring.rotation.y = _phase * 2.0


func _make_model() -> void:
	_begin()
	_bar(Vector3(0,.09,0),Vector3(1.44,.18,1.05),FRAME)
	_bar(Vector3(0,.38,0),Vector3(1.28,.52,.92),PORCELAIN)
	_bar(Vector3(0,.65,0),Vector3(1.44,.1,1.04),STEEL)
	_bar(Vector3(0,.41,.47),Vector3(1.14,.29,.035),FRAME)
	for i in 8:
		_bar(Vector3(-.49+i*.045,.41,.495),Vector3(.018,.19,.03),STEEL)
	for i in 3:
		_bar(Vector3(.17,.48-.067*i,.495),Vector3(.6-.14*i,.031,.02),MINT if i != 2 else SIGNAL)
	for side: float in [-1.0,1.0]:
		_bar(Vector3(side*.6,1.18,-.24),Vector3(.18,1.0,.28),PORCELAIN)
		_bar(Vector3(side*.6,1.18,-.09),Vector3(.072,.82,.032),FRAME)
		_bar(Vector3(side*.6,1.18,-.07),Vector3(.027,.69,.016),LENS)
	_bar(Vector3(0,1.71,-.12),Vector3(1.42,.16,.69),PORCELAIN)
	_bar(Vector3(0,1.715,.24),Vector3(.75,.045,.032),SIGNAL)
	_drum(1.61,.28,.1,FRAME)
	_drum(1.55,.18,.035,MINT)
	_drum(.75,.38,.11,FRAME,.85)
	_drum(.818,.26,.035,LENS)
	for i in 5:
		var shard := CylinderMesh.new()
		shard.radial_segments = 5
		shard.rings = 1
		shard.top_radius = .015
		shard.bottom_radius = .10
		shard.height = .63 if i == 0 else .39
		var rot := Basis(Vector3.UP,i*1.57) * Basis(Vector3.FORWARD,0.0 if i == 0 else .68)
		_part(shard,Vector3.UP*.82 + rot*Vector3.UP*shard.height*.5,Color("956dce") if i%2 else LENS,rot)
	_frame = _end()
	_begin()
	for i in 32:
		var yaw := TAU*i/32.0
		_bar(Vector3(0,0,.4),Vector3(.081,.046,.05),MINT if i%8 else SIGNAL,yaw)
		if i%8 == 0:
			_bar(Vector3(0,0,.43),Vector3(.12,.10,.065),FRAME,yaw)
	_scanner = _end()


static func clear_cache() -> void:
	_frame = null
	_scanner = null
