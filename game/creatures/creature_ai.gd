class_name CreatureAI
extends RefCounted
## Pure decision functions for creature AI (no nodes, no world access) so they are unit-testable.
## A "player snapshot" is {"key": String, "pos": Vector3, "sheltered": bool, "dead": bool, "speed": float,
## "yaw": float, "pitch": float, "flashlight": bool}.
## A "creature snapshot" (other creatures, for predator/prey/lure logic) is {"entity": int, "def": String,
## "pos": Vector3, "prey": bool, "predator": bool, "glow": bool, "dead": false, "sheltered": false, "key": ""}.
## Values are appended to the enums only (anim is replicated as an int).

enum State {
	GRAZE, WANDER, FLEE, PROWL, STALK, CHARGE, BITE, BACKOFF, RETREAT,
	## Stalker: caught in a flashlight beam, recoils (then BACKOFF out of the beam).
	FLINCH,
	## Stalker: the short leap that ends a charge; the bite lands when it ends.
	POUNCE,
	## Stalker: badly hurt, runs off, licks its wounds out of sight and comes back healed.
	WITHDRAW,
	## Ambushers (spire mantis, burrow maw): disguised / buried, waiting.
	HIDDEN,
	## Ambushers: unfolding / erupting (a short tell before the strike).
	UNFOLD,
	## Ambushers: walking back home to hide again.
	RETURN,
	## Glimmer swarm: drifting toward (and swirling around) a light.
	SWARM,
	## Moss leviathan: slow walk to a far waypoint.
	ROAM, MIGRATE, DEN, LISTEN,
}
enum Anim {
	IDLE, WALK, RUN, ATTACK, DEAD,
	## Crouched creep (stalker stalking).
	STALK,
	## Mid-leap.
	POUNCE,
	## Recoiling from light.
	FLINCH,
	## Disguised / buried.
	HIDDEN,
	## Unfolding / erupting.
	EMERGE, SLEEP, DRINK, GROOM, GREET, ALERT,
}
## Stalker pack roles: a lone stalker or a flanker goes for the back; the feinter shows itself in front.
enum Role { SOLO, FEINT, FLANK }

## Added to the aggro range of the player who last hurt the creature.
const PREFERRED_RANGE_MULT: float = 1.5
## Below this bearing error (radians) a stalker on its ring stops sliding sideways.
const RING_ANGLE_DEADZONE: float = 0.12
## Bearing error (radians) at which the sideways slide reaches full speed.
const RING_ANGLE_FULL: float = 0.6


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Nearest attackable player (not sheltered, not dead) within `aggro_range`; the preferred key
## (last attacker) gets a larger range, and thick weather around the player (`sight`) shortens it. Returns the snapshot or {} when there is none.
static func pick_target(pos: Vector3, snaps: Array, aggro_range: float, prefer_key: String = "") -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for s: Dictionary in snaps:
		if bool(s.get("sheltered", false)) or bool(s.get("dead", false)):
			continue
		var d := flat_dist(pos, s["pos"])
		var limit := aggro_range * float(s.get("sight", 1.0)) \
			* (PREFERRED_RANGE_MULT if str(s.get("key", "")) == prefer_key and prefer_key != "" else 1.0)
		if d <= limit and d < best_d:
			best_d = d
			best = s
	return best


## Nearest creature snapshot with `flag` set (e.g. "prey", "glow") within `max_range`, skipping `self_id`.
static func nearest_flagged(pos: Vector3, creature_snaps: Array, flag: String, max_range: float, self_id: int = 0) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for s: Dictionary in creature_snaps:
		if not bool(s.get(flag, false)) or int(s.get("entity", 0)) == self_id or bool(s.get("dead", false)):
			continue
		var d := flat_dist(pos, s["pos"])
		if d <= max_range and d < best_d:
			best_d = d
			best = s
	return best


## Hunters: players first; with nobody around, the nearest prey creature (drifters, lantern grazers).
static func pick_hunt_target(pos: Vector3, snaps: Array, creature_snaps: Array, aggro_range: float,
		prefer_key: String, hunts_prey: bool, self_id: int = 0) -> Dictionary:
	var t := pick_target(pos, snaps, aggro_range, prefer_key)
	if not t.is_empty() or not hunts_prey:
		return t
	return nearest_flagged(pos, creature_snaps, "prey", aggro_range, self_id)


## Snapshots of players within `leash` (flat) of `home`: guardians ignore anyone outside their turf.
static func within_leash(snaps: Array, home: Vector3, leash: float) -> Array:
	var out: Array = []
	for s: Dictionary in snaps:
		if flat_dist(home, s["pos"]) <= leash:
			out.append(s)
	return out


## Drifter: returns the snapshot of a player that scares us (too close, or sprinting nearby), or {}.
static func drifter_threat(pos: Vector3, snaps: Array, p: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for s: Dictionary in snaps:
		if bool(s.get("dead", false)):
			continue
		var d := flat_dist(pos, s["pos"])
		var scared := d <= float(p.get("panic_range", 3.5)) \
			or (d <= float(p.get("sprint_flee_range", 10.0)) and float(s.get("speed", 0.0)) >= float(p.get("sprint_speed_threshold", 6.5)))
		if scared and d < best_d:
			best_d = d
			best = s
	return best


## Grazers: the nearest predator creature within `params.predator_flee_range` (0 = grazers ignore predators).
static func predator_threat(pos: Vector3, creature_snaps: Array, p: Dictionary, self_id: int = 0) -> Dictionary:
	var r := float(p.get("predator_flee_range", 0.0))
	if r <= 0.0:
		return {}
	return nearest_flagged(pos, creature_snaps, "predator", r, self_id)


# --- Stalker: senses ----------------------------------------------------------------------------------

## Horizontal facing of something with yaw `yaw` (Godot forward is -Z).
static func forward_from_yaw(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## World bearing of an XZ direction (the angle `Vector3.rotated(Vector3.UP, a)` adds to).
static func bearing_of(dir: Vector3) -> float:
	return atan2(dir.x, dir.z)


static func dir_from_bearing(bearing: float) -> Vector3:
	return Vector3(sin(bearing), 0.0, cos(bearing))


## 0 when `pos` is dead ahead of the player, PI when it is right behind them.
static func angle_from_facing(player_pos: Vector3, player_yaw: float, pos: Vector3) -> float:
	var to := dir_xz(player_pos, pos)
	if to == Vector3.ZERO:
		return 0.0
	return forward_from_yaw(player_yaw).angle_to(to)


## Is `pos` inside the cone of the player's flashlight (on, in range, within the half angle)?
## Uses the snapshot's yaw and head pitch; the cone starts at `params.flashlight_eye_height`.
static func in_flashlight(pos: Vector3, snap: Dictionary, p: Dictionary) -> bool:
	if not bool(snap.get("flashlight", false)) or bool(snap.get("dead", false)):
		return false
	var yaw := float(snap.get("yaw", 0.0))
	var pitch := float(snap.get("pitch", 0.0))
	var eye: Vector3 = snap["pos"] + Vector3.UP * float(p.get("flashlight_eye_height", 1.5))
	var look := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var to := pos - eye
	var d := to.length()
	if d > float(p.get("flashlight_range", 26.0)) or d < 0.001:
		return false
	return look.angle_to(to) <= deg_to_rad(float(p.get("flashlight_half_angle", 30.0)))


## Any player's flashlight on `pos`? Returns the snapshot of the first one that lights it, or {}.
static func lit_by(pos: Vector3, snaps: Array, p: Dictionary) -> Dictionary:
	for s: Dictionary in snaps:
		if in_flashlight(pos, s, p):
			return s
	return {}


# --- Stalker: pack tactics ----------------------------------------------------------------------------

## Pack role among the stalkers hunting the same target: the lowest id feints, the others flank.
static func pack_role(my_id: int, hunter_ids: Array) -> int:
	if hunter_ids.size() <= 1:
		return Role.SOLO
	var lowest := my_id
	for id: int in hunter_ids:
		lowest = mini(lowest, id)
	return Role.FEINT if lowest == my_id else Role.FLANK


## Where on its ring around the target a stalker wants to be, relative to the target's facing (radians,
## 0 = in front). Feinters show themselves near the front; solo stalkers and flankers work round the back.
static func stalk_goal_angle(role: int, circle_sign: float, p: Dictionary) -> float:
	if role == Role.FEINT:
		return deg_to_rad(float(p.get("feint_angle", 20.0))) * circle_sign
	return (PI - deg_to_rad(float(p.get("flank_offset", 35.0)))) * circle_sign


## Move direction for a stalker circling `center` at `want` +- `margin`: slide round the ring toward
## `goal_bearing` (world) and step in/out to hold the distance. ZERO when in place.
static func ring_dir(pos: Vector3, center: Vector3, goal_bearing: float, want: float, margin: float) -> Vector3:
	var radial := dir_xz(center, pos)
	if radial == Vector3.ZERO:
		radial = dir_from_bearing(goal_bearing)
	var d := flat_dist(pos, center)
	var delta := wrapf(goal_bearing - bearing_of(radial), -PI, PI)
	var out := Vector3.ZERO
	if absf(delta) > RING_ANGLE_DEADZONE:
		var slide := clampf(absf(delta) / RING_ANGLE_FULL, 0.0, 1.0)
		out += radial.rotated(Vector3.UP, PI * 0.5 * signf(delta)) * slide
	if d > want + margin:
		out -= radial
	elif d < want - margin:
		out += radial
	return out.normalized() if out.length_squared() > 0.0001 else Vector3.ZERO


## Ready to charge? After `stalk_time`, a feinter goes at once (it is the distraction); everyone else waits
## until they are off the target's front (`attack_angle` degrees from where it looks) or loses patience.
## Targets without a facing (prey) count as seen from behind.
static func wants_charge(state_time: float, angle_off_facing: float, role: int, p: Dictionary) -> bool:
	if state_time < float(p.get("stalk_time", 3.0)):
		return false
	if role == Role.FEINT:
		return true
	if angle_off_facing >= deg_to_rad(float(p.get("attack_angle", 0.0))):
		return true
	return state_time >= float(p.get("stalk_patience", 0.0))


## Stalker state machine. BITE is a one-shot event: the caller performs the bite and enters BACKOFF.
## `ctx` (all optional): "lit" (in a flashlight), "flinch_ready", "angle" (off the target's facing),
## "role" (Role), "prey" (the target is a creature: short stalk, `prey_stalk_time`, then run it down). Without `params.pounce_range` the charge bites directly (guardians).
static func next_stalker_state(state: int, state_time: float, dist: float, has_target: bool, night: bool,
		hp_frac: float, bite_ready: bool, p: Dictionary, ctx: Dictionary = {}) -> int:
	if state == State.RETREAT:
		return State.RETREAT
	if not night:
		return State.RETREAT
	var withdraws := p.has("return_health_frac")
	if state == State.WITHDRAW:
		var healed := hp_frac >= float(p.get("return_health_frac", 1.0))
		return State.PROWL if healed and state_time >= float(p.get("retreat_time", 8.0)) else State.WITHDRAW
	if hp_frac < float(p.get("retreat_health_frac", 0.3)):
		return State.WITHDRAW if withdraws else State.RETREAT
	if state == State.FLINCH:
		return State.BACKOFF if state_time >= float(p.get("flinch_time", 0.6)) else State.FLINCH
	if state == State.POUNCE:
		return State.BITE if state_time >= float(p.get("pounce_time", 0.4)) else State.POUNCE
	if not has_target:
		return State.PROWL
	var pounce_range := float(p.get("pounce_range", 0.0))
	var lit := p.has("flinch_time") and bool(ctx.get("lit", false)) and bool(ctx.get("flinch_ready", true))
	if lit and state in [State.STALK, State.CHARGE, State.BACKOFF] \
			and (state != State.CHARGE or dist > maxf(pounce_range, float(p.get("bite_range", 2.0)))):
		return State.FLINCH
	var role := int(ctx.get("role", Role.SOLO))
	match state:
		State.STALK:
			if bool(ctx.get("prey", false)):
				return State.CHARGE if state_time >= float(p.get("prey_stalk_time", p.get("stalk_time", 3.0))) else State.STALK
			if wants_charge(state_time, float(ctx.get("angle", PI)), role, p):
				return State.CHARGE
			return State.STALK
		State.CHARGE:
			if role == Role.FEINT and dist <= float(p.get("feint_break_dist", 0.0)):
				return State.BACKOFF
			if pounce_range > 0.0:
				if dist <= pounce_range and bite_ready:
					return State.POUNCE
			elif dist <= float(p.get("bite_range", 2.0)) and bite_ready:
				return State.BITE
			if state_time >= float(p.get("charge_timeout", 6.0)):
				return State.STALK
			return State.CHARGE
		State.BACKOFF:
			return State.STALK if state_time >= float(p.get("backoff_time", 1.5)) else State.BACKOFF
		State.BITE:
			return State.BACKOFF
		_:
			return State.STALK


# --- Ambushers (spire mantis, burrow maw) -------------------------------------------------------------

## HIDDEN -> (victim within strike_range, or hurt) UNFOLD -> (unfold_time) BITE -> CHARGE (chase for
## chase_time within the leash; 0 = no chase) -> RETURN home -> HIDDEN after rehide_time at home.
## BITE is a one-shot event: the caller strikes (if in reach) and enters CHARGE.
static func next_ambusher_state(state: int, state_time: float, dist: float, has_target: bool, hurt: bool,
		bite_ready: bool, home_dist: float, p: Dictionary) -> int:
	match state:
		State.HIDDEN:
			if hurt or (has_target and dist <= float(p.get("strike_range", 4.0))):
				return State.UNFOLD
			return State.HIDDEN
		State.UNFOLD:
			return State.BITE if state_time >= float(p.get("unfold_time", 0.6)) else State.UNFOLD
		State.BITE:
			return State.CHARGE
		State.CHARGE:
			var chase := float(p.get("chase_time", 0.0))
			if not has_target or state_time >= chase or home_dist > float(p.get("leash", 20.0)):
				return State.RETURN
			if dist <= float(p.get("bite_range", 2.0)) and bite_ready:
				return State.BITE
			return State.CHARGE
		State.RETURN:
			if home_dist <= float(p.get("arrive_dist", 1.0)) and state_time >= float(p.get("rehide_time", 2.0)):
				return State.HIDDEN
			return State.RETURN
		_:
			return State.HIDDEN


## Ambusher victims: players plus (territorial) any prey or predator creature within range.
static func pick_ambush_target(pos: Vector3, snaps: Array, creature_snaps: Array, sense_range: float,
		self_id: int = 0) -> Dictionary:
	var t := pick_target(pos, snaps, sense_range)
	if not t.is_empty():
		return t
	var prey := nearest_flagged(pos, creature_snaps, "prey", sense_range, self_id)
	var pred := nearest_flagged(pos, creature_snaps, "predator", sense_range, self_id)
	if prey.is_empty():
		return pred
	if pred.is_empty():
		return prey
	return prey if flat_dist(pos, prey["pos"]) <= flat_dist(pos, pred["pos"]) else pred


# --- Glimmer swarm ------------------------------------------------------------------------------------

## What a swarm drifts toward: a player with a flashlight on (within `attract_range`), else a glowing
## creature (same range), else an exposed player within `aggro_range`. {} when there is nothing.
static func swarm_lure(pos: Vector3, snaps: Array, creature_snaps: Array, attract: float, aggro_range: float,
		self_id: int = 0) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for s: Dictionary in snaps:
		if not bool(s.get("flashlight", false)) or bool(s.get("dead", false)) or bool(s.get("sheltered", false)):
			continue
		var d := flat_dist(pos, s["pos"])
		if d <= attract and d < best_d:
			best_d = d
			best = s
	if not best.is_empty():
		return best
	var glow := nearest_flagged(pos, creature_snaps, "glow", attract, self_id)
	if not glow.is_empty():
		return glow
	return pick_target(pos, snaps, aggro_range)


## Oxygen a swarm drains from a player in `seconds` while within `drain_range` (0 outside).
static func swarm_drain(dist: float, seconds: float, p: Dictionary) -> float:
	if dist > float(p.get("drain_range", 2.5)):
		return 0.0
	return float(p.get("drain_per_s", 1.0)) * seconds


## Swirl around a lure: orbit at `orbit_radius` (tangent) while pulling in/out toward the ring.
static func swarm_dir(pos: Vector3, lure: Vector3, orbit_radius: float, circle_sign: float) -> Vector3:
	var to := dir_xz(pos, lure)
	if to == Vector3.ZERO:
		return Vector3.ZERO
	var d := flat_dist(pos, lure)
	var tangent := to.rotated(Vector3.UP, PI * 0.5 * circle_sign)
	var pull := clampf((d - orbit_radius) / maxf(orbit_radius, 0.1), -1.0, 1.0)
	return (tangent * (1.0 - absf(pull)) + to * pull).normalized()


# --- Moss leviathan -----------------------------------------------------------------------------------

## Players standing under the titan (within `underfoot_radius`, flat, not sheltered or dead).
static func underfoot(pos: Vector3, snaps: Array, radius: float) -> Array:
	var out: Array = []
	for s: Dictionary in snaps:
		if bool(s.get("dead", false)) or bool(s.get("sheltered", false)):
			continue
		if flat_dist(pos, s["pos"]) <= radius:
			out.append(s)
	return out


# --- Herds --------------------------------------------------------------------------------------------

## Where a herd member wanders around: its leader when it has one and is not too far, else its home.
static func herd_center(home: Vector3, has_leader: bool, leader_pos: Vector3) -> Vector3:
	return leader_pos if has_leader else home


# --- Spawning -----------------------------------------------------------------------------------------

## Does the spawn rule allow this creature now? rule: "day" | "night" | "any".
static func spawn_time_ok(rule: String, is_night: bool) -> bool:
	match rule:
		"night":
			return is_night
		"day":
			return not is_night
		_:
			return true


## Is time of day `t` (0..1) inside [from, to]? Wraps past midnight when from > to.
static func in_time_window(t: float, from: float, to: float) -> bool:
	if from <= to:
		return t >= from and t <= to
	return t >= from or t <= to


## Full time rule of a spawn dict: "time" ("day" | "night" | "any") and an optional "window": [from, to]
## (time of day, may wrap).
static func spawn_window_ok(spawn: Dictionary, is_night: bool, time_of_day: float) -> bool:
	if not spawn_time_ok(str(spawn.get("time", "any")), is_night):
		return false
	var w: Variant = spawn.get("window", [])
	if w is Array and (w as Array).size() == 2:
		return in_time_window(time_of_day, float(w[0]), float(w[1]))
	return true


## Biome rule of a spawn dict: "biomes": ["meadow", ...] (missing or empty = anywhere).
static func biome_ok(biome_id: String, spawn: Dictionary) -> bool:
	var list: Variant = spawn.get("biomes", [])
	if not (list is Array) or (list as Array).is_empty():
		return true
	return (list as Array).has(biome_id)


## Group size for one spawn: `params.group_min`..`group_max` (1 when unset), from a 0..1 roll.
static func group_size(params: Dictionary, roll: float) -> int:
	var lo := maxi(1, int(params.get("group_min", 1)))
	var hi := maxi(lo, int(params.get("group_max", lo)))
	return lo + mini(hi - lo, int(floor(roll * float(hi - lo + 1))))


## max_alive scaled lightly with player count (`players_per_extra` > 0: +1 per that many extra players).
static func max_alive_for(spawn: Dictionary, params: Dictionary, player_count: int) -> int:
	var base := int(spawn.get("max_alive", 0))
	var per_extra := int(params.get("players_per_extra", 0))
	if per_extra > 0 and player_count > 1:
		base += (player_count - 1) / per_extra
	return base


## Is `pos` an acceptable spawn point? `player_positions` are all players.
static func is_valid_spawn_pos(pos: Vector3, player_positions: Array, pod_pos: Vector3, min_player_dist: float,
		max_player_dist: float, pod_safe_radius: float, sheltered: bool, half_extent: float) -> bool:
	if sheltered or player_positions.is_empty():
		return false
	if absf(pos.x) > half_extent or absf(pos.z) > half_extent:
		return false
	if flat_dist(pos, pod_pos) < pod_safe_radius:
		return false
	var nearest: float = INF
	for pp: Vector3 in player_positions:
		nearest = minf(nearest, flat_dist(pos, pp))
	return nearest >= min_player_dist and nearest <= max_player_dist


## Should a creature this far from every player be removed?
static func should_despawn_far(pos: Vector3, player_positions: Array, despawn_distance: float) -> bool:
	if player_positions.is_empty():
		return false
	for pp: Vector3 in player_positions:
		if flat_dist(pos, pp) <= despawn_distance:
			return false
	return true


## Unit XZ direction from a to b (ZERO when they coincide).
static func dir_xz(from: Vector3, to: Vector3) -> Vector3:
	var d := Vector3(to.x - from.x, 0.0, to.z - from.z)
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.ZERO
