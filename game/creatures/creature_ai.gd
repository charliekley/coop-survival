class_name CreatureAI
extends RefCounted
## Pure decision functions for creature AI (no nodes, no world access) so they are unit-testable.
## A "player snapshot" is {"key": String, "pos": Vector3, "sheltered": bool, "dead": bool, "speed": float}.

enum State { GRAZE, WANDER, FLEE, PROWL, STALK, CHARGE, BITE, BACKOFF, RETREAT }
enum Anim { IDLE, WALK, RUN, ATTACK, DEAD }

## Added to the aggro range of the player who last hurt the creature.
const PREFERRED_RANGE_MULT: float = 1.5


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Nearest attackable player (not sheltered, not dead) within `aggro_range`; the preferred key
## (last attacker) gets a larger range. Returns the snapshot or {} when there is none.
static func pick_target(pos: Vector3, snaps: Array, aggro_range: float, prefer_key: String = "") -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for s: Dictionary in snaps:
		if bool(s.get("sheltered", false)) or bool(s.get("dead", false)):
			continue
		var d := flat_dist(pos, s["pos"])
		var limit := aggro_range * (PREFERRED_RANGE_MULT if str(s.get("key", "")) == prefer_key and prefer_key != "" else 1.0)
		if d <= limit and d < best_d:
			best_d = d
			best = s
	return best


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


## Stalker state machine. BITE is a one-shot event: the caller performs the bite and enters BACKOFF.
static func next_stalker_state(state: int, state_time: float, dist: float, has_target: bool, night: bool,
		hp_frac: float, bite_ready: bool, p: Dictionary) -> int:
	if state == State.RETREAT:
		return State.RETREAT
	if not night or hp_frac < float(p.get("retreat_health_frac", 0.3)):
		return State.RETREAT
	if not has_target:
		return State.PROWL
	match state:
		State.STALK:
			return State.CHARGE if state_time >= float(p.get("stalk_time", 3.0)) else State.STALK
		State.CHARGE:
			if dist <= float(p.get("bite_range", 2.0)) and bite_ready:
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


## Does the spawn rule allow this creature now? rule: "day" | "night" | "any".
static func spawn_time_ok(rule: String, is_night: bool) -> bool:
	match rule:
		"night":
			return is_night
		"day":
			return not is_night
		_:
			return true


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
