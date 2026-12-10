class_name GrazerBrain
extends CreatureBrain
## Passive grazers (drifters, lantern grazers): graze, wander, flee players who run at them or hit them,
## and flee predators (`params.predator_flee_range`). Herd members (`c.leader_id`) wander around their
## leader, so families stay together.

var _flee_t: float = 0.0
var _flee_from: Vector3 = Vector3.ZERO
var _idle_t: float = 0.0
var _wander_target: Vector3 = Vector3.ZERO


func start(c: Creature) -> void:
	c.enter_state(CreatureAI.State.GRAZE)
	_idle_t = idle_time(c, "graze")


func tick(_c: Creature, delta: float) -> void:
	_flee_t = maxf(0.0, _flee_t - delta)


func on_hurt(c: Creature, _attacker_key: String, attacker_pos: Vector3) -> void:
	_flee_from = attacker_pos
	_flee_t = c.p("flee_time", 4.0)


func decide(c: Creature, _dt: float) -> void:
	var threat := CreatureAI.drifter_threat(c.position, c.service.get_player_snapshots(), c.def.params)
	if threat.is_empty():
		threat = CreatureAI.predator_threat(c.position, c.service.get_creature_snapshots(), c.def.params, c.entity_id)
	if not threat.is_empty():
		_flee_from = threat["pos"]
		_flee_t = maxf(_flee_t, c.p("flee_time", 4.0))
	if _flee_t > 0.0:
		if c.state != CreatureAI.State.FLEE:
			c.enter_state(CreatureAI.State.FLEE)
		var away := -CreatureAI.dir_xz(c.position, _flee_from)
		if away == Vector3.ZERO:
			away = Vector3(c.rng.randf_range(-1, 1), 0, c.rng.randf_range(-1, 1)).normalized()
		c.set_move(c.steer(away), c.def.run_speed, CreatureAI.Anim.RUN)
		return
	if c.state == CreatureAI.State.FLEE:
		c.enter_state(CreatureAI.State.GRAZE)
		_idle_t = idle_time(c, "graze")
	if c.state == CreatureAI.State.GRAZE:
		c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
		if c.state_time >= _idle_t:
			var center := _herd_center(c)
			var radius := c.p("wander_radius", 10.0) if center == c.home else c.p("herd_radius", c.p("wander_radius", 10.0))
			_wander_target = c.pick_wander_point(radius, center)
			c.enter_state(CreatureAI.State.WANDER)
	else:
		var to := CreatureAI.dir_xz(c.position, _wander_target)
		if CreatureAI.flat_dist(c.position, _wander_target) <= c.p("arrive_dist", 1.0) or c.state_time >= c.p("wander_max", 8.0):
			c.enter_state(CreatureAI.State.GRAZE)
			_idle_t = idle_time(c, "graze")
		else:
			c.set_move(c.steer(to), c.def.move_speed, CreatureAI.Anim.WALK)


## Family members wander around their leader (if it is still alive), the leader around its home.
func _herd_center(c: Creature) -> Vector3:
	if c.leader_id == 0 or c.leader_id == c.entity_id:
		return c.home
	var leader := c.service.get_creature(c.leader_id)
	var alive := leader != null and leader.is_alive()
	if not alive:
		c.leader_id = 0
	return CreatureAI.herd_center(c.home, alive, leader.position if alive else Vector3.ZERO)
