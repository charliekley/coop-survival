class_name StalkerBrain
extends CreatureBrain
## Night predators (stalkers) and guardians (wreck crawlers).
##
## PROWL (no prey) -> STALK: creep round the target at `stalk_distance`, working toward its back (pairs:
## one feints from the front while the other flanks) -> CHARGE once behind it (or out of patience) ->
## POUNCE (a short leap; the bite lands at the end) -> BACKOFF -> STALK. A flashlight on it makes it
## FLINCH and back out of the beam (then it circles the other way). Badly hurt it WITHDRAWs, heals out of
## sight and comes back; at dawn it RETREATs and despawns. With no player around it hunts prey creatures.
## Features switch on by params: `pounce_range`, `flinch_time`, `pack_tactics`, `hunts_prey`,
## `return_health_frac`; wreck crawlers use none of them.

var _misses := 0
var _rest := 0.0
var _fright := Vector3.ZERO
var _idle_t: float = 0.0
var _wander_target: Vector3 = Vector3.ZERO
var _circle_sign: float = 1.0
var _retreat_dir: Vector3 = Vector3.ZERO
var _flinch_cd: float = 0.0
var _lunge_dir: Vector3 = Vector3.ZERO
var _light_from: Vector3 = Vector3.ZERO


func start(c: Creature) -> void:
	_circle_sign = 1.0 if c.rng.randf() < 0.5 else -1.0
	c.enter_state(CreatureAI.State.PROWL)
	_idle_t = idle_time(c, "prowl")


func tick(c: Creature, delta: float) -> void:
	_rest = maxf(0.0, _rest - delta)
	_flinch_cd = maxf(0.0, _flinch_cd - delta)
	if c.state == CreatureAI.State.WITHDRAW and c.state_time >= c.p("withdraw_run_time", 0.0):
		c.health = minf(c.def.max_health, c.health + c.p("regen_per_s", 0.0) * delta)


## Hunters break off a stalk and stand still; one that is already attacking or escaping does not.
func listens(c: Creature, from: Vector3) -> bool:
	if c.state != CreatureAI.State.PROWL and c.state != CreatureAI.State.STALK:
		return false
	c.target_key = ""
	c.hold(from, CreatureAI.Anim.IDLE)
	return true


func decide(c: Creature, _dt: float) -> void:
	var all_snaps := c.service.get_player_snapshots()
	var snaps := all_snaps
	var leash := c.p("leash", 0.0)
	if leash > 0.0:
		snaps = CreatureAI.within_leash(snaps, c.home, leash)
	var animals := c.service.get_creature_snapshots()
	var target := CreatureAI.pick_hunt_target(c.position, snaps, animals,
			c.def.aggro_range, c.last_attacker, c.p("hunts_prey") > 0.0, c.entity_id)
	if c.def.behaviour == Creature.PREDATOR:
		if c.state == CreatureAI.State.POUNCE or (c.state == CreatureAI.State.CHARGE and c.target_key != ""):
			# Keep tracking the original mark. Losing it means a miss, never a free hit.
			target = locked_target(c.target_key, snaps, animals)
			if not target.is_empty() and CreatureAI.flat_dist(c.position, target["pos"]) > c.def.aggro_range * 1.25:
				target = {}
		elif _rest > 0.0:
			target = {}
		elif not target.is_empty() and not target.has("entity") and c.p("hunts_prey") > 0.0:
			var prey := CreatureAI.nearest_flagged(c.position, animals, "prey", 9.0, c.entity_id)
			if not prey.is_empty() and distracted(c.position, target, prey, c.last_attacker):
				target = prey
	var has_target := not target.is_empty()
	var dist: float = CreatureAI.flat_dist(c.position, target["pos"]) if has_target else INF
	c.target_key = CreatureService.snapshot_key(target)
	# Guardians defend their home at any hour; stalkers hunt at night and in dust storms.
	var night := c.service.is_hunting_time() or c.def.behaviour == Creature.GUARDIAN
	var lit_by := CreatureAI.lit_by(c.position, all_snaps, c.def.params) if c.p("flinch_time") > 0.0 else {}
	var role := CreatureAI.Role.SOLO
	if c.p("pack_tactics") > 0.0 and has_target and not target.has("entity"):
		role = CreatureAI.pack_role(c.entity_id, c.service.hunters_of(c.target_key))
	var angle := PI
	if has_target and target.has("yaw"):
		angle = CreatureAI.angle_from_facing(target["pos"], float(target["yaw"]), c.position)
	var ctx := {"lit": not lit_by.is_empty(), "flinch_ready": _flinch_cd <= 0.0, "angle": angle, "role": role,
		"prey": has_target and target.has("entity")}
	var prev := c.state
	var nxt := CreatureAI.next_stalker_state(c.state, c.state_time, dist, has_target, night,
			c.get_health_frac(), c.attack_cd <= 0.0, c.def.params, ctx)
	if nxt == CreatureAI.State.BITE:
		# A pounce can miss: the bite only lands if the prey is still in reach when the leap ends.
		if has_target and dist <= c.p("bite_range", 2.0) + c.p("pounce_reach", 0.0):
			_misses = 0
			c.bite(target)
		else:
			c.attack_cd = c.def.attack_interval
			_record_miss(c)
		nxt = CreatureAI.State.BACKOFF
		prev = -1
	if prev == CreatureAI.State.CHARGE and nxt in [CreatureAI.State.STALK, CreatureAI.State.PROWL]:
		_record_miss(c)
		if _rest > 0.0:
			nxt = CreatureAI.State.PROWL
	if nxt != prev:
		_on_enter(c, nxt, prev, target, has_target, lit_by)
	_act(c, target, has_target, dist, role, not lit_by.is_empty())


func _on_enter(c: Creature, nxt: int, prev: int, target: Dictionary, has_target: bool, lit_by: Dictionary) -> void:
	c.enter_state(nxt)
	match nxt:
		CreatureAI.State.STALK:
			if prev == CreatureAI.State.BACKOFF:
				c.state_time = maxf(0.0, c.p("stalk_time", 3.0) - c.p("restalk_time", 1.5))
		CreatureAI.State.RETREAT, CreatureAI.State.WITHDRAW:
			_retreat_dir = -CreatureAI.dir_xz(c.position, target["pos"]) if has_target else Vector3.ZERO
			if _retreat_dir == Vector3.ZERO:
				_retreat_dir = -CreatureAI.dir_xz(c.position, c.service.nearest_player_pos(c.position))
			if _retreat_dir == Vector3.ZERO:
				_retreat_dir = Vector3.FORWARD.rotated(Vector3.UP, c.rng.randf() * TAU)
		CreatureAI.State.PROWL:
			_idle_t = idle_time(c, "prowl")
		CreatureAI.State.FLINCH:
			_flinch_cd = c.p("flinch_cooldown", 0.0)
			_light_from = lit_by["pos"] if not lit_by.is_empty() else c.position
			# Come back from the other side.
			_circle_sign = -_circle_sign
		CreatureAI.State.POUNCE:
			_lunge_dir = CreatureAI.dir_xz(c.position, target["pos"]) if has_target else -c.basis.z


func _act(c: Creature, target: Dictionary, has_target: bool, dist: float, role: int, lit: bool) -> void:
	match c.state:
		CreatureAI.State.RETREAT:
			c.set_move(c.steer(_retreat_dir), c.def.run_speed, CreatureAI.Anim.RUN)
			if c.state_time >= c.p("retreat_time", 8.0):
				c.service.server_remove(c.entity_id)
		CreatureAI.State.WITHDRAW:
			if c.state_time < c.p("withdraw_run_time", 0.0):
				c.set_move(c.steer(_retreat_dir), c.def.run_speed, CreatureAI.Anim.RUN)
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.STALK)
		CreatureAI.State.PROWL:
			if _rest > 4.0:
				c.set_move(c.steer(_fright), c.def.run_speed, CreatureAI.Anim.RUN)
			elif _rest > 0.0:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.STALK)
			else:
				_prowl(c)
		CreatureAI.State.STALK:
			_stalk(c, target, role, lit)
		CreatureAI.State.CHARGE:
			c.set_move(c.steer(CreatureAI.dir_xz(c.position, target["pos"])), c.def.run_speed, CreatureAI.Anim.RUN)
		CreatureAI.State.POUNCE:
			# The leap holds its line (dodge it!) but stops short of overshooting a prey that stood still.
			var landed := has_target and dist <= c.p("pounce_stop", 1.0)
			var d := _lunge_dir if not landed and c.can_leap(_lunge_dir, c.p("leap_clearance", 1.5)) else Vector3.ZERO
			c.set_move(d, c.p("pounce_speed", c.def.run_speed), CreatureAI.Anim.POUNCE)
			if d == Vector3.ZERO:
				c.anim = CreatureAI.Anim.POUNCE
		CreatureAI.State.FLINCH:
			# Recoil away from the light, still facing it.
			var away := -CreatureAI.dir_xz(c.position, _light_from)
			c.set_move(c.steer(away), c.p("flinch_speed", 0.0), CreatureAI.Anim.FLINCH)
			var face := CreatureAI.dir_xz(c.position, _light_from)
			if face != Vector3.ZERO:
				c.rotation.y = atan2(-face.x, -face.z)
		CreatureAI.State.BACKOFF:
			if has_target:
				# Back off sideways, out of the beam / out of reach, then stalk again.
				var away := -CreatureAI.dir_xz(c.position, target["pos"])
				var side := away.rotated(Vector3.UP, PI * 0.5 * _circle_sign)
				c.set_move(c.steer((away + side * c.p("backoff_side", 0.0)).normalized()), c.def.move_speed,
						CreatureAI.Anim.WALK)
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
	if has_target and dist < INF and c.state == CreatureAI.State.STALK and not c.is_moving():
		c.hold(target["pos"], CreatureAI.Anim.STALK)


func _stalk(c: Creature, target: Dictionary, role: int, lit: bool) -> void:
	var tp: Vector3 = target["pos"]
	var want := c.p("stalk_distance", 10.0)
	var margin := c.p("stalk_margin", 2.0)
	var crouched := c.p("crouch_stalk") > 0.0
	var gait := CreatureAI.Anim.STALK if crouched else CreatureAI.Anim.WALK
	var radial := CreatureAI.dir_xz(tp, c.position)
	if lit and radial != Vector3.ZERO:
		# Caught in a beam it can't flinch from yet: slip sideways out of it, fast.
		var slip := (radial.rotated(Vector3.UP, PI * 0.5 * _circle_sign) + radial * 0.5).normalized()
		c.set_move(c.steer(slip), c.def.run_speed, CreatureAI.Anim.RUN)
		return
	var d: Vector3
	if target.has("yaw") and c.p("pack_tactics") > 0.0:
		var facing := CreatureAI.bearing_of(CreatureAI.forward_from_yaw(float(target["yaw"])))
		var goal := facing + CreatureAI.stalk_goal_angle(role, _circle_sign, c.def.params)
		d = CreatureAI.ring_dir(c.position, tp, goal, want, margin)
	else:
		# Classic circling (guardians, prey): close in, then orbit.
		var dist := CreatureAI.flat_dist(c.position, tp)
		var to := CreatureAI.dir_xz(c.position, tp)
		if dist > want + margin:
			d = to
		elif dist < want - margin:
			d = -to
		else:
			d = to.rotated(Vector3.UP, PI * 0.5 * _circle_sign)
	var speed := c.p("stalk_speed", c.def.move_speed)
	c.set_move(c.steer(d), speed, gait)


func _prowl(c: Creature) -> void:
	var slow := c.p("prowl_speed_mult", 0.6)
	if c.is_moving() and (CreatureAI.flat_dist(c.position, _wander_target) <= c.p("arrive_dist", 1.0) \
			or c.state_time >= c.p("wander_max", 6.0)):
		c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
		_idle_t = idle_time(c, "prowl")
		c.state_time = 0.0
	elif not c.is_moving() and c.state_time >= _idle_t:
		_wander_target = c.pick_wander_point(c.p("prowl_radius", 10.0))
		c.state_time = 0.0
		c.set_move(c.steer(CreatureAI.dir_xz(c.position, _wander_target)), c.def.move_speed * slow, CreatureAI.Anim.WALK)
	elif c.is_moving():
		c.set_move(c.steer(CreatureAI.dir_xz(c.position, _wander_target)), c.def.move_speed * slow, CreatureAI.Anim.WALK)

static func locked_target(key: String, players: Array, animals: Array) -> Dictionary:
	for group: Array in [players, animals]:
		for snap: Dictionary in group:
			if CreatureService.snapshot_key(snap) == key and not snap.get("dead", false) and not snap.get("sheltered", false):
				return snap
	return {}


static func distracted(pos: Vector3, player: Dictionary, prey: Dictionary, attacker: String) -> bool:
	var distance := CreatureAI.flat_dist(pos, player["pos"])
	return distance > 10.0 and float(player.get("speed", 0.0)) < 5.0 \
			and not player.get("flashlight", false) and player["key"] != attacker \
			and CreatureAI.flat_dist(pos, prey["pos"]) < distance * 0.6


func _record_miss(c: Creature) -> void:
	if c.def.behaviour != Creature.PREDATOR:
		return
	_misses += 1
	if _misses >= 2:
		_misses = 0
		_rest = 8.0
		_fright = c.basis.z.normalized()
		_circle_sign *= -1.0
