class_name AmbusherBrain
extends CreatureBrain
## Ambush predators: the spire mantis (disguised as a rock spire) and the burrow maw (buried, feelers
## showing). HIDDEN until a player or a prey/predator creature comes within `strike_range` (or it is hit)
## -> UNFOLD (the tell: `unfold_time`) -> strike (lands if the victim is still within `bite_range`) ->
## CHARGE: chase for `chase_time` inside `leash` (0 = stays put) -> RETURN home -> hide again after
## `rehide_time`. Burrowers (`creep_speed` > 0) creep underground toward anyone within `sense_range` and
## make wherever they erupt their new home (`rehome`); the mantis steps into its strike (`unfold_lunge`).

var _hurt: bool = false


func start(c: Creature) -> void:
	c.enter_state(CreatureAI.State.HIDDEN)
	c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.HIDDEN)


func on_hurt(_c: Creature, _attacker_key: String, _attacker_pos: Vector3) -> void:
	_hurt = true


func decide(c: Creature, _dt: float) -> void:
	var hidden := c.state == CreatureAI.State.HIDDEN
	var sense := c.p("sense_range", c.p("strike_range", 4.0)) if hidden else c.def.aggro_range
	var snaps := c.service.get_player_snapshots()
	var target := CreatureAI.pick_ambush_target(c.position, snaps, c.service.get_creature_snapshots(), sense, c.entity_id)
	if target.is_empty() and c.last_attacker != "" and not hidden:
		target = CreatureAI.pick_target(c.position, snaps, c.def.aggro_range, c.last_attacker)
	var has_target := not target.is_empty()
	var dist: float = CreatureAI.flat_dist(c.position, target["pos"]) if has_target else INF
	c.target_key = CreatureService.snapshot_key(target)
	var prev := c.state
	var nxt := CreatureAI.next_ambusher_state(c.state, c.state_time, dist, has_target, _hurt, c.attack_cd <= 0.0,
			CreatureAI.flat_dist(c.position, c.home), c.def.params)
	_hurt = false
	if nxt == CreatureAI.State.BITE:
		if has_target and dist <= c.p("bite_range", 2.0):
			c.bite(target)
		else:
			c.attack_cd = c.def.attack_interval
		nxt = CreatureAI.State.CHARGE
		prev = -1
	if nxt != prev:
		c.enter_state(nxt)
		if nxt == CreatureAI.State.UNFOLD and c.p("rehome") > 0.0:
			c.home = c.position
	match c.state:
		CreatureAI.State.HIDDEN:
			var creep := c.p("creep_speed")
			if creep > 0.0 and has_target and dist > c.p("strike_range", 4.0) * 0.5:
				c.set_move(c.steer(CreatureAI.dir_xz(c.position, target["pos"])), creep, CreatureAI.Anim.HIDDEN)
				c.anim = CreatureAI.Anim.HIDDEN
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.HIDDEN)
		CreatureAI.State.UNFOLD:
			var lunge := c.p("unfold_lunge")
			if has_target and lunge > 0.0 and dist > c.p("bite_range", 2.0) * 0.5:
				# The mantis steps into its strike as it unfolds.
				c.set_move(c.steer(CreatureAI.dir_xz(c.position, target["pos"])), lunge, CreatureAI.Anim.EMERGE)
			elif has_target:
				c.hold(target["pos"], CreatureAI.Anim.EMERGE)
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.EMERGE)
		CreatureAI.State.CHARGE:
			if c.p("chase_time") > 0.0 and has_target and dist > c.p("bite_range", 2.0) * 0.7:
				c.set_move(c.steer(CreatureAI.dir_xz(c.position, target["pos"])), c.def.run_speed, CreatureAI.Anim.RUN)
			elif has_target:
				c.hold(target["pos"], CreatureAI.Anim.IDLE)
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
		CreatureAI.State.RETURN:
			if CreatureAI.flat_dist(c.position, c.home) > c.p("arrive_dist", 1.0):
				c.set_move(c.steer(CreatureAI.dir_xz(c.position, c.home)), c.def.move_speed, CreatureAI.Anim.WALK)
			else:
				c.set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
