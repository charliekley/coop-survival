class_name SwarmBrain
extends CreatureBrain
## Glimmer swarm: drifts about its home until a light draws it (a flashlight within `attract_range`, then
## glowing creatures, then any exposed player within `aggro_range`), swirls round it at `orbit_radius` and,
## while within `drain_range` of a player, drains their suit oxygen (`drain_per_s`, sent every
## `drain_tick` seconds). Hitting it scatters it for `scatter_time`. Leaves when its time window ends.

var _circle_sign: float = 1.0
var _scatter_t: float = 0.0
var _scatter_from: Vector3 = Vector3.ZERO
var _drain_acc: float = 0.0
var _wander_target: Vector3 = Vector3.ZERO
var _retreat_dir: Vector3 = Vector3.ZERO


func start(c: Creature) -> void:
	_circle_sign = 1.0 if c.rng.randf() < 0.5 else -1.0
	c.enter_state(CreatureAI.State.WANDER)
	_wander_target = c.pick_wander_point(c.p("wander_radius", 10.0))


func tick(_c: Creature, delta: float) -> void:
	_scatter_t = maxf(0.0, _scatter_t - delta)


func on_hurt(c: Creature, _attacker_key: String, attacker_pos: Vector3) -> void:
	_scatter_t = c.p("scatter_time", 2.0)
	_scatter_from = attacker_pos


func decide(c: Creature, dt: float) -> void:
	if c.state == CreatureAI.State.RETREAT or not c.service.in_time_window(c.def):
		if c.state != CreatureAI.State.RETREAT:
			c.enter_state(CreatureAI.State.RETREAT)
			_retreat_dir = Vector3.FORWARD.rotated(Vector3.UP, c.rng.randf() * TAU)
		c.set_move(c.steer(_retreat_dir), c.def.run_speed, CreatureAI.Anim.RUN)
		if c.state_time >= c.p("retreat_time", 6.0):
			c.service.server_remove(c.entity_id)
		return
	if _scatter_t > 0.0:
		if c.state != CreatureAI.State.FLEE:
			c.enter_state(CreatureAI.State.FLEE)
		var away := -CreatureAI.dir_xz(c.position, _scatter_from)
		c.set_move(c.steer(away if away != Vector3.ZERO else Vector3.FORWARD), c.def.run_speed, CreatureAI.Anim.RUN)
		_drain_acc = 0.0
		return
	var lure := CreatureAI.swarm_lure(c.position, c.service.get_player_snapshots(), c.service.get_creature_snapshots(),
			c.p("attract_range", 30.0), c.def.aggro_range, c.entity_id)
	c.target_key = CreatureService.snapshot_key(lure)
	if lure.is_empty():
		if c.state != CreatureAI.State.WANDER:
			c.enter_state(CreatureAI.State.WANDER)
		if CreatureAI.flat_dist(c.position, _wander_target) <= c.p("arrive_dist", 1.0) or c.state_time >= c.p("wander_max", 8.0):
			_wander_target = c.pick_wander_point(c.p("wander_radius", 10.0))
			c.state_time = 0.0
		c.set_move(c.steer(CreatureAI.dir_xz(c.position, _wander_target)), c.def.move_speed, CreatureAI.Anim.WALK)
		_drain_acc = 0.0
		return
	if c.state != CreatureAI.State.SWARM:
		c.enter_state(CreatureAI.State.SWARM)
	var lp: Vector3 = lure["pos"]
	var dist := CreatureAI.flat_dist(c.position, lp)
	var orbit := c.p("orbit_radius", 1.5)
	var d := CreatureAI.swarm_dir(c.position, lp, orbit, _circle_sign)
	var speed := c.def.run_speed if dist > orbit * 3.0 else c.def.move_speed
	c.set_move(c.steer(d), speed, CreatureAI.Anim.RUN if speed > c.def.move_speed else CreatureAI.Anim.WALK)
	if lure.has("entity") or str(lure.get("key", "")) == "":
		return
	_drain_acc += CreatureAI.swarm_drain(dist, dt, c.def.params)
	if _drain_acc > 0.0 and _drain_acc >= c.p("drain_per_s", 1.0) * c.p("drain_tick", 1.0):
		c.service.server_drain(c, str(lure["key"]), _drain_acc)
		_drain_acc = 0.0
