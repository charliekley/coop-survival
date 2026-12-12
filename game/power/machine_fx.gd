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
	if _light != null:
		_light.light_energy = 0.0


func _process(delta: float) -> void:
	var on := _machine.powered
	var target := spin_speed if on else 0.0
	if on and spin_by_output and _machine.machine_def != null and _machine.machine_def.power > 0.0:
		target = spin_speed * clampf(_machine.output_now / _machine.machine_def.power, 0.0, 2.0)
	_speed = move_toward(_speed, target, delta * spin_speed / maxf(0.01, spin_ease))
	if _spin != null and _speed != 0.0:
		_spin.rotate_object_local(spin_axis.normalized(), _speed * delta)
	_t += delta
	if _light != null:
		var e := light_energy * (1.0 - pulse_depth * 0.5 + pulse_depth * 0.5 * sin(_t * pulse_speed)) if on else 0.0
		_light.light_energy = lerpf(_light.light_energy, e, minf(1.0, delta * 4.0))
