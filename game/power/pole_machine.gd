class_name PoleMachine
extends Machine
## Power pole: no behaviour, extends link range.


func machine_tick(_delta: float) -> void:
	var stats := world.power.get_network_stats(self)
	set_status("Network: %d machines" % int(stats["machines"]))
