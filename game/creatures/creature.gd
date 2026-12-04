class_name Creature
extends Node3D
## One creature (replicated). The server runs the AI (`server_step`) and owns health; the
## MultiplayerSynchronizer (authority 1) pushes `net_pos`/`net_yaw`/`anim`/`health`/`hit_seq` and
## clients interpolate. Layer 5 collider + Interactable("Attack") let players hit it.

const COLLISION_LAYER_CREATURE: int = 16
## World (1) + structure (4).
const OBSTACLE_MASK: int = 1 | 4
const STEER_ANGLES: Array[float] = [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9]
const SYNC_INTERVAL: float = 0.1
const SYNC_PROPS: Array[String] = ["net_pos", "net_yaw", "anim", "health", "hit_seq"]
const ATTACK_ANIM_TIME: float = 0.3
const SMOOTH_RATE: float = 12.0
const FLASH_TIME: float = 0.25
const BOUNDS_MARGIN: float = 20.0
const BASE_COLLIDER_RADIUS: float = 0.6
const STALKER_BOX := Vector3(0.9, 0.9, 1.9)
## Behaviour id of territorial creatures (stalker logic, any hour, leashed to `home`).
const GUARDIAN := "guardian"
## Client sounds: hostile creatures growl when they start a charge; grazers chirp now and then.
const SOUND_HIT := "creature_hit"
const SOUND_GROWL := "creature_predator_growl"
const SOUND_GRAZER := "creature_grazer"
const GROWL_COOLDOWN: float = 4.0
const GRAZER_CALL_MIN: float = 8.0
const GRAZER_CALL_MAX: float = 20.0

var def: CreatureDef
var entity_id: int = 0
var world: World
var service: CreatureService

# Replicated state.
var net_pos: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var anim: int = CreatureAI.Anim.IDLE
var health: float = 1.0
var hit_seq: int = 0

# Server-only state.
var state: int = CreatureAI.State.GRAZE
var state_time: float = 0.0
var dead: bool = false
var last_attacker: String = ""
var home: Vector3 = Vector3.ZERO
var rng := RandomNumberGenerator.new()
var _decide_t: float = 0.0
var _move_dir: Vector3 = Vector3.ZERO
var _move_speed: float = 0.0
var _attack_cd: float = 0.0
var _flee_t: float = 0.0
var _flee_from: Vector3 = Vector3.ZERO
var _wander_target: Vector3 = Vector3.ZERO
var _idle_t: float = 0.0
var _circle_sign: float = 1.0
var _death_t: float = 0.0
var _retreat_dir: Vector3 = Vector3.ZERO
var _attack_anim_t: float = 0.0

# Client visuals.
var _visuals: CreatureVisuals
var _body: StaticBody3D
var _interactable: Interactable
var _anim_clock: float = 0.0
var _flash: float = 0.0
var _seen_hit_seq: int = 0
var _death_progress: float = 0.0
var _last_anim: int = CreatureAI.Anim.IDLE
var _sound_cd: float = 0.0
var _sound_started: bool = false
## Separate from `rng` so client-side sound timing never shifts the server AI's random draws.
var _sound_rng := RandomNumberGenerator.new()


func p(key: String, fallback: float = 0.0) -> float:
	return float(def.params.get(key, fallback))


func _ready() -> void:
	world = World.of(self)
	service = world.creatures
	set_multiplayer_authority(1)
	_seen_hit_seq = hit_seq
	_build_collider()
	_build_sync()
	_visuals = CreatureVisuals.new()
	add_child(_visuals.build(def.behaviour, float(entity_id) * 1.7))
	rng.seed = entity_id * 7919 + 13
	if world.is_server():
		home = position
		_circle_sign = 1.0 if rng.randf() < 0.5 else -1.0
		_enter_state(CreatureAI.State.GRAZE if def.behaviour == "passive_grazer" else CreatureAI.State.PROWL)
		_idle_t = rng.randf_range(p("graze_min", 1.0), maxf(p("graze_max", 2.0), 1.1))


func _build_collider() -> void:
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.collision_layer = COLLISION_LAYER_CREATURE
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	if def.behaviour == "passive_grazer":
		var sph := SphereShape3D.new()
		sph.radius = BASE_COLLIDER_RADIUS
		cs.shape = sph
	else:
		var box := BoxShape3D.new()
		box.size = STALKER_BOX
		cs.shape = box
	_body.add_child(cs)
	add_child(_body)
	_interactable = Interactable.new()
	_interactable.name = "Interactable"
	_interactable.use_prompt = "Attack"
	_interactable.target_id = entity_id
	_interactable.used.connect(_on_used)
	add_child(_interactable)


func _build_sync() -> void:
	var cfg := SceneReplicationConfig.new()
	for prop in SYNC_PROPS:
		var np := NodePath(":" + prop)
		cfg.add_property(np)
		cfg.property_set_spawn(np, true)
		cfg.property_set_replication_mode(np, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	var sync := MultiplayerSynchronizer.new()
	sync.name = "Sync"
	sync.replication_config = cfg
	sync.replication_interval = SYNC_INTERVAL
	add_child(sync)


func _on_used(_player: Player, item_id: String) -> void:
	if service:
		service.request_attack(entity_id, item_id)


func is_alive() -> bool:
	return not dead and health > 0.0


func get_health_frac() -> float:
	return clampf(health / maxf(def.max_health, 0.001), 0.0, 1.0)


# --- Client: interpolation + visuals ----------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null:
		return
	if not world.is_server():
		var k := clampf(SMOOTH_RATE * delta, 0.0, 1.0)
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	if hit_seq != _seen_hit_seq:
		_seen_hit_seq = hit_seq
		_flash = FLASH_TIME
		Sfx.play_3d(self, SOUND_HIT, global_position)
	_update_sounds(delta)
	_flash = maxf(0.0, _flash - delta)
	if anim == CreatureAI.Anim.DEAD:
		_death_progress = minf(1.0, _death_progress + delta / maxf(p("death_time", 1.5), 0.1))
	_anim_clock += delta
	var night := 0.0
	if world.time_service and world.time_service.is_night():
		night = 1.0
	_visuals.animate(_anim_clock, anim, night, _flash / FLASH_TIME, _death_progress)


func _update_sounds(delta: float) -> void:
	_sound_cd -= delta
	if anim == CreatureAI.Anim.DEAD:
		return
	if def.behaviour == "passive_grazer":
		if _sound_cd <= 0.0:
			if _sound_started:
				Sfx.play_3d(self, SOUND_GRAZER, global_position)
			_sound_started = true
			_sound_cd = _sound_rng.randf_range(GRAZER_CALL_MIN, GRAZER_CALL_MAX)
		return
	if anim == CreatureAI.Anim.RUN and _last_anim != CreatureAI.Anim.RUN and _sound_cd <= 0.0:
		Sfx.play_3d(self, SOUND_GROWL, global_position)
		_sound_cd = GROWL_COOLDOWN
	_last_anim = anim


# --- Server: AI -------------------------------------------------------------------------------------

## One server step. Decisions at `decision_interval`; movement every call.
func server_step(delta: float) -> void:
	if dead:
		_death_t -= delta
		if _death_t <= 0.0:
			service.server_remove(entity_id)
		return
	state_time += delta
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_flee_t = maxf(0.0, _flee_t - delta)
	_decide_t += delta
	if _decide_t >= p("decision_interval", 0.1):
		_decide_t = 0.0
		if def.behaviour == "passive_grazer":
			_decide_drifter()
		else:
			_decide_stalker()
	_apply_move(delta)
	_attack_anim_t = maxf(0.0, _attack_anim_t - delta)
	if _attack_anim_t > 0.0:
		anim = CreatureAI.Anim.ATTACK
	net_pos = position
	net_yaw = rotation.y


func _enter_state(s: int) -> void:
	state = s
	state_time = 0.0


# Drifter ----------------------------------------------------------------------------------------------

func _decide_drifter() -> void:
	var threat := CreatureAI.drifter_threat(position, service.get_player_snapshots(), def.params)
	if not threat.is_empty():
		_flee_from = threat["pos"]
		_flee_t = maxf(_flee_t, p("flee_time", 4.0))
	if _flee_t > 0.0:
		if state != CreatureAI.State.FLEE:
			_enter_state(CreatureAI.State.FLEE)
		var away := -CreatureAI.dir_xz(position, _flee_from)
		if away == Vector3.ZERO:
			away = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
		_set_move(_steer(away), def.run_speed, CreatureAI.Anim.RUN)
		return
	if state == CreatureAI.State.FLEE:
		_enter_state(CreatureAI.State.GRAZE)
		_idle_t = rng.randf_range(p("graze_min", 1.0), maxf(p("graze_max", 2.0), 1.1))
	if state == CreatureAI.State.GRAZE:
		_set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
		if state_time >= _idle_t:
			_wander_target = _pick_wander_point(p("wander_radius", 10.0))
			_enter_state(CreatureAI.State.WANDER)
	else:
		var to := CreatureAI.dir_xz(position, _wander_target)
		if CreatureAI.flat_dist(position, _wander_target) <= p("arrive_dist", 1.0) or state_time >= p("wander_max", 8.0):
			_enter_state(CreatureAI.State.GRAZE)
			_idle_t = rng.randf_range(p("graze_min", 1.0), maxf(p("graze_max", 2.0), 1.1))
		else:
			_set_move(_steer(to), def.move_speed, CreatureAI.Anim.WALK)


func _pick_wander_point(radius: float) -> Vector3:
	var a := rng.randf() * TAU
	var r := rng.randf_range(radius * 0.3, radius)
	return home + Vector3(cos(a) * r, 0, sin(a) * r)


# Stalker ----------------------------------------------------------------------------------------------

func _decide_stalker() -> void:
	var snaps := service.get_player_snapshots()
	var leash := p("leash", 0.0)
	if leash > 0.0:
		snaps = CreatureAI.within_leash(snaps, home, leash)
	var target := CreatureAI.pick_target(position, snaps, def.aggro_range, last_attacker)
	var has_target := not target.is_empty()
	var dist: float = CreatureAI.flat_dist(position, target["pos"]) if has_target else INF
	# Guardians defend their home at any hour; stalkers hunt at night and in dust storms.
	var night := service.is_hunting_time() or def.behaviour == GUARDIAN
	var prev := state
	var nxt := CreatureAI.next_stalker_state(state, state_time, dist, has_target, night,
			get_health_frac(), _attack_cd <= 0.0, def.params)
	if nxt == CreatureAI.State.BITE:
		_bite(target)
		nxt = CreatureAI.State.BACKOFF
		prev = -1
	if nxt != prev:
		_enter_state(nxt)
		if nxt == CreatureAI.State.STALK and prev == CreatureAI.State.BACKOFF:
			state_time = maxf(0.0, p("stalk_time", 3.0) - p("restalk_time", 1.5))
		if nxt == CreatureAI.State.RETREAT:
			state_time = 0.0
			_retreat_dir = -CreatureAI.dir_xz(position, target["pos"]) if has_target else Vector3.ZERO
			if _retreat_dir == Vector3.ZERO:
				var np := service.nearest_player_pos(position)
				_retreat_dir = -CreatureAI.dir_xz(position, np)
			if _retreat_dir == Vector3.ZERO:
				_retreat_dir = Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		if nxt == CreatureAI.State.PROWL:
			_idle_t = rng.randf_range(p("prowl_min", 1.0), maxf(p("prowl_max", 2.0), 1.1))
	match state:
		CreatureAI.State.RETREAT:
			_set_move(_steer(_retreat_dir), def.run_speed, CreatureAI.Anim.RUN)
			if state_time >= p("retreat_time", 8.0):
				service.server_remove(entity_id)
		CreatureAI.State.PROWL:
			_prowl()
		CreatureAI.State.STALK:
			var tp: Vector3 = target["pos"]
			var to := CreatureAI.dir_xz(position, tp)
			var want := p("stalk_distance", 10.0)
			var margin := p("stalk_margin", 2.0)
			var d: Vector3
			if dist > want + margin:
				d = to
			elif dist < want - margin:
				d = -to
			else:
				d = to.rotated(Vector3.UP, PI * 0.5 * _circle_sign)
			_set_move(_steer(d), def.move_speed, CreatureAI.Anim.WALK)
		CreatureAI.State.CHARGE:
			_set_move(_steer(CreatureAI.dir_xz(position, target["pos"])), def.run_speed, CreatureAI.Anim.RUN)
		CreatureAI.State.BACKOFF:
			if has_target:
				_set_move(_steer(-CreatureAI.dir_xz(position, target["pos"])), def.move_speed, CreatureAI.Anim.WALK)
			else:
				_set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)


func _prowl() -> void:
	if _move_speed > 0.0 and (CreatureAI.flat_dist(position, _wander_target) <= p("arrive_dist", 1.0) or state_time >= p("wander_max", 6.0)):
		_set_move(Vector3.ZERO, 0.0, CreatureAI.Anim.IDLE)
		_idle_t = rng.randf_range(p("prowl_min", 1.0), maxf(p("prowl_max", 2.0), 1.1))
		state_time = 0.0
	elif _move_speed <= 0.0 and state_time >= _idle_t:
		_wander_target = _pick_wander_point(p("prowl_radius", 10.0))
		state_time = 0.0
		_set_move(_steer(CreatureAI.dir_xz(position, _wander_target)), def.move_speed * 0.6, CreatureAI.Anim.WALK)
	elif _move_speed > 0.0:
		_set_move(_steer(CreatureAI.dir_xz(position, _wander_target)), def.move_speed * 0.6, CreatureAI.Anim.WALK)


func _bite(target: Dictionary) -> void:
	_attack_cd = def.attack_interval
	_attack_anim_t = ATTACK_ANIM_TIME
	anim = CreatureAI.Anim.ATTACK
	service.server_creature_bite(self, str(target["key"]), def.damage)


## Called by the service when hurt.
func server_on_hurt(attacker_key: String, attacker_pos: Vector3) -> void:
	if attacker_key != "":
		last_attacker = attacker_key
	var away := -CreatureAI.dir_xz(position, attacker_pos)
	if def.behaviour == "passive_grazer":
		_flee_from = attacker_pos
		_flee_t = p("flee_time", 4.0)
	if away != Vector3.ZERO:
		var kb := p("knockback", 0.0)
		var np := position + away * kb
		if _can_stand(np):
			position = Vector3(np.x, _ground_y(np), np.z)
			net_pos = position


func server_die() -> void:
	dead = true
	anim = CreatureAI.Anim.DEAD
	_death_t = p("death_time", 1.5)
	_move_speed = 0.0
	_body.collision_layer = 0


# Movement ---------------------------------------------------------------------------------------------

func _set_move(dir: Vector3, speed: float, a: int) -> void:
	_move_dir = dir
	if dir == Vector3.ZERO or speed <= 0.0:
		_move_speed = 0.0
		anim = CreatureAI.Anim.IDLE
		return
	_move_speed = speed
	anim = a


func _ground_y(pos: Vector3) -> float:
	return world.get_height(pos.x, pos.z) + p("hover", 0.5)


func _can_stand(pos: Vector3) -> bool:
	var half := world.environment.get_world_size() * 0.5 - BOUNDS_MARGIN
	if absf(pos.x) > half or absf(pos.z) > half:
		return false
	if def.params.has("avoid_shelter") and world.is_safe_from_creatures(pos):
		return false
	return true


## Pick the first direction near `desired` that is free (slope, shelter, obstacle ray).
func _steer(desired: Vector3) -> Vector3:
	if desired == Vector3.ZERO:
		return Vector3.ZERO
	for a in STEER_ANGLES:
		var d := desired.rotated(Vector3.UP, a)
		if _dir_ok(d):
			return d
	return Vector3.ZERO


func _dir_ok(d: Vector3) -> bool:
	var look := position + d * p("lookahead", 1.5)
	if not _can_stand(look):
		return false
	var slope := absf(world.get_height(look.x, look.z) - world.get_height(position.x, position.z)) / p("lookahead", 1.5)
	if slope > p("max_slope", 0.8):
		return false
	if is_inside_tree():
		var space := get_world_3d().direct_space_state
		var from := position + Vector3.UP * p("ray_height", 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, from + d * p("ray_dist", 2.5), OBSTACLE_MASK)
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _apply_move(delta: float) -> void:
	if _move_speed > 0.0 and _move_dir != Vector3.ZERO:
		var np := position + _move_dir * _move_speed * delta
		if _can_stand(np):
			position = Vector3(np.x, _ground_y(np), np.z)
		var target_yaw := atan2(-_move_dir.x, -_move_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(p("turn_rate", 5.0) * delta, 0.0, 1.0))
	else:
		position.y = lerpf(position.y, _ground_y(position), clampf(delta * 4.0, 0.0, 1.0))
