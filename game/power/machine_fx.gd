class_name MachineFx
extends Node3D
## Client-side life for a machine model: spins a part (rotor, drum, arm) and lights a glow while the
## parent Machine is powered; wind turbines spin with their output. Nothing runs headless.

## Part to rotate (child of the machine) and its local axis.
@export var spin_path: NodePath
@export var spin_axis: Vector3 = Vector3.UP
## Radians per second at full speed.
@export var spin_speed: float = 1.5
## Scale the spin by output_now / MachineDef.power (generators such as the wind turbine).
@export var spin_by_output: bool = false
## Light switched on (and gently pulsed) while powered.
@export var light_path: NodePath
@export var light_energy: float = 1.0
@export var pulse_speed: float = 2.0
@export_range(0.0, 1.0) var pulse_depth: float = 0.25
## Seconds to spin up / down.
@export var spin_ease: float = 1.5

@export_enum("Free","Smelter","Extractor","Assembler","Centrifuge","Stirrer","Arc") var cycle := 0
enum Cycle { FREE, SMELTER, EXTRACTOR, ASSEMBLER, CENTRIFUGE, STIRRER, ARC }
var _cycle_part: Node3D
var _rest := Transform3D.IDENTITY
var _phase := 0.0
var _machine: Machine
var _spin: Node3D
var _light: Light3D
var _speed: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	_machine = get_parent() as Machine
	if DisplayServer.get_name() == "headless" or _machine == null:
		set_process(false)
		return
	_spin = get_node_or_null(spin_path) as Node3D if not spin_path.is_empty() else null
	_light = get_node_or_null(light_path) as Light3D if not light_path.is_empty() else null
	if cycle != Cycle.FREE:
		match cycle:
			Cycle.SMELTER:
				_install("kiln_front")
				_cycle_part = _install("kiln_gate")
			Cycle.EXTRACTOR:
				_install("extractor_skirt")
				_cycle_part = _install("feed_screw")
			Cycle.ARC:
				_cycle_part = _install("arc_gate")
			_:
				_cycle_part = _spin
		if _cycle_part != null:
			_rest = _cycle_part.transform
	if _light != null:
		_light.light_energy = 0.0
		_light.distance_fade_enabled = true
		_light.distance_fade_begin = 24.0
		_light.distance_fade_length = 12.0


func _process(delta: float) -> void:
	delta = _machine.visual_step(delta)
	if delta <= 0.0:
		return
	var on := _machine.powered
	if cycle != Cycle.FREE:
		_work_cycle(delta)
		on = on and _machine.progress > 0.0
	var target := spin_speed if on else 0.0
	if on and spin_by_output and _machine.machine_def != null and _machine.machine_def.power > 0.0:
		target = spin_speed * clampf(_machine.output_now / _machine.machine_def.power, 0.0, 2.0)
	_speed = move_toward(_speed, target, delta * spin_speed / maxf(0.01, spin_ease))
	if cycle == Cycle.FREE and _spin != null and _speed != 0.0:
		_spin.rotate_object_local(spin_axis.normalized(), _speed * delta)
	_t += delta
	if _light != null:
		var e := light_energy * (1.0 - pulse_depth * 0.5 + pulse_depth * 0.5 * sin(_t * pulse_speed)) if on else 0.0
		_light.light_energy = lerpf(_light.light_energy, e, minf(1.0, delta * 4.0))


func _install(id: String) -> Node3D:
	var holder := Node3D.new()
	holder.name = id
	add_child(holder)
	SalvageModel.new().attach(holder,id)
	return holder


## The drive follows replicated job progress. Pausing power freezes the mechanism.
## End poses return to the starting position to handle consecutive batches.
static func stroke(p: float) -> float:
	return smoothstep(.12,.67,p)*(1.0-smoothstep(.77,1.0,p))


func _work_cycle(delta: float) -> void:
	if _cycle_part == null:
		return
	if not _machine.powered and _machine.progress > 0.0:
		return
	var target := clampf(_machine.progress,0.0,1.0)
	if target < _phase-.4:
		_phase = target
	else:
		_phase = move_toward(_phase,target,delta*2.4)
	var travel := stroke(_phase)
	var xf := _rest
	match cycle:
		Cycle.SMELTER:
			xf.origin.y += .387*travel
		Cycle.ARC:
			xf.origin.y += .464*travel
		Cycle.EXTRACTOR:
			xf.origin.y -= .131*travel
			xf.basis = Basis(Vector3.UP,TAU*4*_phase)
		Cycle.ASSEMBLER:
			xf.basis = Basis(Vector3.UP,-1.16*travel)*_rest.basis
			xf.origin.y -= .104*sin(PI*travel)
		Cycle.CENTRIFUGE,Cycle.STIRRER:
			var revolutions := 5 if cycle == Cycle.CENTRIFUGE else 2
			xf.basis = Basis(Vector3.UP,TAU*revolutions*smoothstep(0.0,1.0,_phase))*_rest.basis
	_cycle_part.transform = xf
