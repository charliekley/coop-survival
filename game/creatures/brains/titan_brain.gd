class_name TitanBrain
extends CreatureBrain
## Moss leviathan: an enormous, peaceful walker. ROAMs between far waypoints (within `roam_radius` of
## home, preferring its spawn biomes), rests a while (GRAZE), and ignores everything, attacks included.
## Anyone standing under it (`underfoot_radius`) gets stomped for `stomp_damage` every `stomp_interval`.

var _idle_t: float = 0.0
var _waypoint: Vector3 = Vector3.ZERO
var _stomp_t: float = 0.0


func start(c: Creature) -> void:
	c.enter_state(CreatureAI.State.GRAZE)
	_idle_t = idle_time(c, "graze")


func tick(_c: Creature, delta: float) -> void:
	_stomp_t += delta


func decide(c: Creature, _dt: float) -> void:
	if _stomp_t >= c.p("stomp_interval", 1.0):
		var under := CreatureAI.underfoot(c.position, c.service.get_player_snapshots(), c.p("underfoot_radius", 3.0))
		if not under.is_empty():
			_stomp_t = 0.0
			for s: Dictionary in under:
				c.bite(s, c.p("stomp_damage", 10.0))
	match c.state:
		CreatureAI.State.GRAZE:
			c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
			if c.state_time >= _idle_t:
				_waypoint = _pick_waypoint(c)
				c.enter_state(CreatureAI.State.ROAM)
		_:
			if CreatureAI.flat_dist(c.position, _waypoint) <= c.p("arrive_dist", 2.0) or c.state_time >= c.p("wander_max", 40.0):
				c.enter_state(CreatureAI.State.GRAZE)
				_idle_t = idle_time(c, "graze")
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
			else:
				c.set_move(c.steer(CreatureAI.dir_xz(c.position, _waypoint)), c.def.move_speed, CreatureAI.Anim.WALK)


## A far point round home, in one of the titan's spawn biomes when a few tries find one.
func _pick_waypoint(c: Creature) -> Vector3:
	var radius := c.p("roam_radius", 40.0)
	var pt := c.pick_wander_point(radius)
	for i in int(c.p("waypoint_tries", 4.0)):
		if CreatureAI.biome_ok(c.service.biome_at(pt), c.def.spawn):
			return pt
		pt = c.pick_wander_point(radius)
	return pt
