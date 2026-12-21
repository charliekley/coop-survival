class_name ModBench
extends StationGeometry
## Clients send only the job name. Costs and outputs come from the host.
const JOBS := {
	"repair": ["Restore relay", {"broken_relay":1,"copper_wire":1}, {"reserve_mod":1}],
	"strip": ["Strip for parts", {"broken_relay":1}, {"scrap_metal":1,"copper_wire":1}],
	"rebuild": ["Rebuild relay", {"metal_plate":2,"resin":1}, {"broken_relay":1}],
	"lens": ["Prism", {"reserve_mod":1,"lumen_cap":2,"glow_crystal":1}, {"lens_mod":1}],
	"drive": ["Torque", {"reserve_mod":1,"chitin_shard":2,"heat_core":1}, {"drive_mod":1}],
	"lung": ["Gill", {"reserve_mod":1,"stalker_gland":1,"chitin_shard":1}, {"lung_mod":1}],
	"unlens": ["Remove prism", {"lens_mod":1}, {"reserve_mod":1}],
	"undrive": ["Remove drive", {"drive_mod":1}, {"reserve_mod":1}],
	"unlung": ["Remove filter", {"lung_mod":1}, {"reserve_mod":1}],
}
static var _shell: ArrayMesh
static var _head: ArrayMesh
var _carriage: MeshInstance3D
var _phase := 0.0


func _on_interacted(_player: Player) -> void:
	world.request_ui("mod_bench", {"bench":entity_id})


func pre_tick(_dt: float) -> void:
	_wants_power = true


func machine_tick(dt: float) -> void:
	progress = maxf(0.0,progress-dt*1.25)
	set_status("Ready" if powered else "Requires 8 W")


static func reason(pack: Inventory, job: String) -> String:
	if not JOBS.has(job) or pack == null:
		return "Unavailable"
	var copy := pack.duplicate_inventory()
	if not copy.remove_all(JOBS[job][1]):
		return "Missing parts"
	return "" if copy.can_add_all(JOBS[job][2]) else "Backpack full"


func server_configure(key: String, request: Dictionary) -> String:
	# PowerService validates sender and distance before calling us.
	if not is_server() or not powered or world.survival.is_dead(key):
		return "Bench offline"
	var job := str(request.get("job",""))
	var pack := world.inventory.get_player_inventory(key)
	var problem := reason(pack,job)
	if problem != "":
		return problem
	pack.remove_all(JOBS[job][1])
	for id: String in JOBS[job][2]:
		pack.add(id, JOBS[job][2][id])
	progress = 1.0
	world.inventory.server_changed(pack.inventory_id)
	return ""


func _ready() -> void:
	super._ready()
	if DisplayServer.get_name() == "headless":
		return
	if _shell == null:
		_build()
	var body := MeshInstance3D.new()
	body.mesh = _shell
	add_child(body)
	_carriage = MeshInstance3D.new()
	_carriage.mesh = _head
	add_child(_carriage)
	set_process(true)


func _process(delta: float) -> void:
	if not powered:
		return
	var dt := visual_step(delta)
	if dt > 0.0:
		_phase += dt
		var press := smoothstep(0.0,0.42,progress) * (1.0-smoothstep(0.62,1.0,progress))
		_carriage.position.x = 0.34 * sin(_phase * 1.7) * (1.0-press)
		_carriage.position.y = -0.092 * press - 0.022 * pow(cos(_phase * 1.7),6)


func _build() -> void:
	_begin()
	_bar(Vector3(0,.12,0),Vector3(1.61,.16,.95),FRAME)
	_bar(Vector3(0,.49,0),Vector3(1.48,.66,.83),STEEL)
	_bar(Vector3(0,.84,0),Vector3(1.76,.13,1.04),PORCELAIN)
	_bar(Vector3(0,.92,0),Vector3(1.22,.036,.84),FRAME)
	for i in 15:
		_bar(Vector3((i-7)*.073,.94,.34),Vector3(.009,.006,.07 if i%3==0 else .033),PORCELAIN)
	for side in [-1,1]:
		var x := .69 * float(side)
		_bar(Vector3(x,1.18,-.32),Vector3(.17,.58,.22),STEEL)
		_bar(Vector3(x,1.4,-.32),Vector3(.184,.12,.23),SIGNAL)
		_bar(Vector3(x,.928,.14),Vector3(.12,.045,.49),FRAME)
		for i in 5:
			_bar(Vector3(x,.955,.08*i),Vector3(.078,.016,.038),MINT if i==0 else STEEL)
		_bar(Vector3(x*.42,.97,.02),Vector3(.1,.064,.28),STEEL)
		_bar(Vector3(x*.37,1.01,.02),Vector3(.04,.068,.28),SIGNAL)
		_bar(Vector3(x,.48,.431),Vector3(.11,.55,.095),PORCELAIN)
	for i in 3:
		var y := .295+i*.19
		_bar(Vector3(-.27,y,.432),Vector3(.69,.16,.07),PORCELAIN)
		_bar(Vector3(-.27,y+.025,.478),Vector3(.4,.034,.04),FRAME)
		_bar(Vector3(-.55,y,.472),Vector3(.04,.073,.02),SIGNAL)
	_bar(Vector3(.35,.5,.439),Vector3(.5,.55,.067),FRAME)
	for i in 7:
		_bar(Vector3(.35,.3+i*.048,.479),Vector3(.37,.019,.026),STEEL)
	_bar(Vector3(.35,.7,.475),Vector3(.34,.04,.026),LENS)
	_bar(Vector3(0,1.5,-.32),Vector3(1.61,.14,.27),PORCELAIN)
	_bar(Vector3(0,1.49,-.17),Vector3(1.26,.064,.05),FRAME)
	_bar(Vector3(0,1.43,-.22),Vector3(1.15,.024,.068),MINT)
	_drum(.965,.204,.05,STEEL)
	_drum(.998,.16,.021,MINT)
	_drum(1.015,.132,.025,FRAME)
	_shell = _end()
	_begin()
	_bar(Vector3(0,1.48,-.05),Vector3(.25,.18,.36),FRAME)
	_bar(Vector3(0,1.425,.02),Vector3(.28,.16,.25),SIGNAL)
	_drum(1.292,.098,.12,STEEL)
	_drum(1.218,.069,.044,LENS)
	_drum(1.165,.035,.064,FRAME,1.8)
	_head = _end()


static func clear_cache() -> void:
	_shell = null
	_head = null
