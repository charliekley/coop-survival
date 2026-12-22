class_name GrazerBrain
extends CreatureBrain
## Passive grazers (drifters, lantern grazers): graze, wander, flee players who run at them or hit them,
## and flee predators (`params.predator_flee_range`). Herd members (`c.leader_id`) wander around their
## leader, so families stay together.

var _flee_t: float = 0.0
var _flee_from: Vector3 = Vector3.ZERO
var _idle_t: float = 0.0
const LAMP_CONE := {"flashlight_range":14.0,"flashlight_half_angle":19.0}
const PATCH_RADIUS := 10.0
const DRIZZLE := "Drizzle"
var _pasture := Vector3.INF
var _detour := 0.0
var _attention := 0.0
var _quiet := 0.0
var _interest := Vector3.INF
var _wander_target: Vector3 = Vector3.ZERO


func start(c: Creature) -> void:
	c.enter_state(CreatureAI.State.GRAZE)
	_idle_t = idle_time(c, "graze")


func tick(_c: Creature, delta: float) -> void:
	_flee_t = maxf(0.0, _flee_t - delta)
	_detour = maxf(0.,_detour-delta)
	_attention = maxf(0.,_attention-delta)
	_quiet = maxf(0.,_quiet-delta)


func on_hurt(c: Creature, _attacker_key: String, attacker_pos: Vector3) -> void:
	_flee_from = attacker_pos
	_flee_t = c.p("flee_time", 4.0)


## Stops grazing and looks up, unless it is running or something nearer is worth running from.
func listens(c: Creature, from: Vector3) -> bool:
	if _flee_t > 0.0 or c.state in [CreatureAI.State.FLEE, CreatureAI.State.DEN] \
			or not CreatureAI.drifter_threat(c.position, c.service.get_player_snapshots(), c.service.temper(c.def)).is_empty() \
			or not CreatureAI.predator_threat(c.position, c.service.get_creature_snapshots(), c.def.params, c.entity_id).is_empty():
		return false
	c.alarm_source = Vector3.INF
	c.hold(from, CreatureAI.Anim.ALERT)
	return true


func decide(c: Creature, _dt: float) -> void:
	var players := c.service.get_player_snapshots()
	var threat := CreatureAI.drifter_threat(c.position, players, c.service.temper(c.def))
	c.alarm_source = Vector3.INF
	if threat.is_empty():
		var animals := c.service.get_creature_snapshots()
		threat = CreatureAI.predator_threat(c.position, animals, c.def.params, c.entity_id)
		if not threat.is_empty():
			c.alarm_source = threat["pos"]
		elif _flee_t <= 0.0:
			# A nearby drifter or lantern grazer can warn us beyond our own sight.
			# Never echo a borrowed alarm or run away from the messenger.
			var caller := CreatureAI.nearest_flagged(c.position, animals, "calling", 10.0, c.entity_id)
			if not caller.is_empty():
				_flee_from = caller["alarm"]
				_flee_t = 2.4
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
	if _react(c,players):
		return
	if c.nest_slot>=0 and _family(c):
		return
	if c.nest_slot<0 and c.world.time_service.storm.phase!=StormCycle.Phase.CLEAR:
		_settle(c,c.home,CreatureAI.Anim.SLEEP)
		return
	if c.state in [CreatureAI.State.FLEE, CreatureAI.State.MIGRATE, CreatureAI.State.DEN, CreatureAI.State.LISTEN]:
		c.enter_state(CreatureAI.State.GRAZE)
		_idle_t = idle_time(c, "graze")
	if c.state == CreatureAI.State.GRAZE:
		var groom := c.def.id=="lantern_grazer" and c.state_time>1.6 and c.state_time<3.1
		var pause := CreatureAI.Anim.GROOM
		if groom and c.world.time_service.weather.name_at(c.position)==DRIZZLE:
			pause = CreatureAI.Anim.DRINK  # Drinking the rain off the leaves.
		c.set_move(Vector3.ZERO,0.,pause if groom else CreatureAI.Anim.IDLE)
		if c.state_time >= _idle_t:
			var center := _pasture if c.nest_slot>=0 else _herd_center(c)
			var radius := 2.6 if c.nest_slot>=0 else c.p("wander_radius", 10.0)
			if c.nest_slot<0 and center!=c.home:
				radius = c.p("herd_radius",radius)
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


## A short turn precedes avoidance. Repeated stimuli have a cooldown so they cannot
## hold an animal in place. Predator and sprint checks always take priority.
func _react(c: Creature, players: Array) -> bool:
	if _quiet<=0:
		var beam := CreatureAI.lit_by(c.position,players,LAMP_CONE)
		_interest = beam.pos if not beam.is_empty() else c.service.nearest_hum(c.position)
		if not _interest.is_finite():
			for snap: Dictionary in players:
				if not snap.dead and snap.speed>1.5 and CreatureAI.flat_dist(c.position,snap.pos)<8.0:
					_interest = snap.pos
					break
		if _interest.is_finite():
			_quiet = 9.
			_attention = 2.4
			c.enter_state(CreatureAI.State.LISTEN)
	if _attention<=0 or c.state!=CreatureAI.State.LISTEN:
		return false
	if _attention>1.3:
		_face(c,_interest,CreatureAI.Anim.ALERT)
	else:
		c.set_move(c.steer(CreatureAI.dir_xz(_interest,c.position)),c.def.move_speed,CreatureAI.Anim.WALK)
	return true


func _face(c: Creature, target: Vector3, pose: int) -> void:
	c.set_move(Vector3.ZERO,0.,pose)
	var d := CreatureAI.dir_xz(c.position,target)
	if d!=Vector3.ZERO:
		c.rotation.y = lerp_angle(c.rotation.y,atan2(-d.x,-d.z),.42)


func _settle(c: Creature, target: Vector3, pose: int) -> void:
	if _travel(c,target,.28):
		return
	if c.state!=CreatureAI.State.DEN:
		c.enter_state(CreatureAI.State.DEN)
	if pose!=CreatureAI.Anim.SLEEP:
		var cycle := fmod(c.state_time,13.0)
		var start_at := .69*maxi(0,c.nest_slot)
		if cycle<start_at or cycle>start_at+3.25:
			pose = CreatureAI.Anim.GROOM if cycle>7.0 and cycle<9.0 else CreatureAI.Anim.IDLE
	_face(c,c.home,pose)


func _travel(c: Creature, destination: Vector3, reach: float) -> bool:
	if CreatureAI.flat_dist(c.position,destination)<=reach:
		return false
	if c.state!=CreatureAI.State.MIGRATE:
		c.enter_state(CreatureAI.State.MIGRATE)
	if _detour>0.:
		c.set_move(Vector3.ZERO,0.,CreatureAI.Anim.ALERT)
		return true
	var dir := c.steer(CreatureAI.dir_xz(c.position,destination))
	if dir==Vector3.ZERO or c.state_time>20.:
		# Leave blocked herds a pause between attempts instead of testing every ray each tick.
		_detour = 1.6
		c.enter_state(CreatureAI.State.MIGRATE)
		c.set_move(Vector3.ZERO,0.,CreatureAI.Anim.ALERT)
		return true
	c.set_move(dir,c.def.move_speed*(1.12 if c.nest_slot==1 else 1.),CreatureAI.Anim.WALK)
	return true


func _feeding_ground(c: Creature) -> Vector3:
	var bearing := fposmod(c.home.x*.81+c.home.z*.63,TAU)
	var here := c.service.biome_at(c.home)
	for i in 8:
		var pt := c.home+Vector3.RIGHT.rotated(Vector3.UP,bearing+i*TAU/8.)*PATCH_RADIUS
		pt.y = c.ground_y(pt)
		if c.can_stand(pt) and absf(pt.y-c.home.y)<3. and (c.service.biome_at(pt)==here or CreatureAI.biome_ok(c.service.biome_at(pt),c.service.spawn_rule(c.def))) and not c.world.is_safe_from_creatures(pt):
			return pt
	return c.home


func _family(c: Creature) -> bool:
	var clock := c.world.time_service
	var t := clock.get_time_of_day()
	var dawn := clock.config.night_end
	var dusk := clock.config.night_start
	var storm := clock.storm.phase!=StormCycle.Phase.CLEAR
	if storm or t<dawn+.045 or t>dusk-.07:
		var berth := c.home+Vector3.BACK.rotated(Vector3.UP,c.nest_slot*PI*.5)*.91
		var pose := CreatureAI.Anim.SLEEP
		if not storm and not c.service.is_night():
			pose = CreatureAI.Anim.DRINK if t<dawn+.045 else CreatureAI.Anim.GREET
		_settle(c,berth,pose)
		return true
	if not _pasture.is_finite():
		_pasture = _feeding_ground(c)
	var destination := _pasture+Vector3.BACK.rotated(Vector3.UP,c.nest_slot*PI*.5)*1.2
	var reach := .95 if c.state==CreatureAI.State.MIGRATE else 4.5
	if _travel(c,destination,reach):
		return true
	if c.nest_slot==1 and c.leader_id>0:
		var leader := c.service.get_creature(c.leader_id)
		if leader!=null and leader.is_alive() and CreatureAI.flat_dist(c.position,leader.position)>4.5:
			return _travel(c,leader.position,2.0)
	return false
