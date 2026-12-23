class_name Creature
extends Node3D
## One creature (replicated). The server runs the AI (`server_step`, decisions in a `CreatureBrain` picked
## by `def.behaviour`) and owns health; the MultiplayerSynchronizer (authority 1) pushes
## `net_pos`/`net_yaw`/`anim`/`health`/`hit_seq` and clients interpolate. Layer 5 collider +
## Interactable("Attack") let players hit it. Sounds and animation are client-side presentation.

const COLLISION_LAYER_CREATURE: int = 16
## World (1) + structure (4).
const OBSTACLE_MASK: int = 1 | 4
const STEER_ANGLES: Array[float] = [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9]
const SYNC_INTERVAL: float = 0.1
const SYNC_PROPS: Array[String] = ["net_pos", "net_yaw", "anim", "health", "hit_seq"]
const ATTACK_ANIM_TIME: float = 0.3
const SMOOTH_RATE: float = 12.0
const FLASH_TIME: float = 0.25
## Metres past the draw distance where animation still runs (covers the fade and camera motion).
const ANIMATE_MARGIN: float = 10.0
const BOUNDS_MARGIN: float = 20.0
const BASE_COLLIDER_RADIUS: float = 0.6
const STALKER_BOX := Vector3(0.9, 0.9, 1.9)
## How fast an idle creature settles onto its hover height (per second).
const SETTLE_RATE: float = 4.0
## Host: the model is drawn between the last two physics ticks so movement is smooth at any frame
## rate; a jump longer than this (spawn, teleport) snaps instead.
const VISUAL_SNAP_DISTANCE: float = 3.0
## Behaviour ids (CreatureDef.behaviour).
const GRAZER := "passive_grazer"
const PREDATOR := "night_predator"
## Night amount a wary grazer's lure is drawn with: below the day value, so it is all but out.
const DARK_LURE := -0.2
## Territorial creatures (stalker logic, any hour, leashed to `home`).
const GUARDIAN := "guardian"
const AMBUSHER := "ambusher"
const SWARM := "swarm"
const TITAN := "titan"
const ATTACK_PROMPT := "Attack"
## Glow ramp at dusk / dawn: night-time glow is full with the sun this far below the horizon and gone with
## it this high (sine of its elevation), so swarms and glowing creatures brighten through twilight.
const TWILIGHT_SUN_LOW: float = -0.05
const TWILIGHT_SUN_HIGH: float = 0.2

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

# Server-only state (brains read and write these).
var state: int = CreatureAI.State.GRAZE
var state_time: float = 0.0
var dead: bool = false
var alarm_source := Vector3.INF  # Only direct sightings may warn neighbours.
var last_attacker: String = ""
var home: Vector3 = Vector3.ZERO
var rng := RandomNumberGenerator.new()
## Herd leader entity id (lantern grazer families); 0 = none. Saved with persistent creatures.
var leader_id: int = 0
var nest_slot := -1
const YOUNG_SCALE := .66


## Key of the player (or "c<id>" of the creature) this creature is hunting; "" = none. Pack tactics use it.
var target_key: String = ""
var attack_cd: float = 0.0
var brain: CreatureBrain
## Server: the horizon giant was heard; animals stop and face it for a moment (`hush`).
var _hush_t: float = 0.0
var _hush_at: Vector3 = Vector3.ZERO
var _decide_t: float = 0.0
var _range_timer := 0.0
var _distant := false
var _pose_time := 0.0
var _last_pose := -1

## Cosmetic cadence. Movement, audio and server timers keep running every tick.
const MID_POSE_RANGE := 38.0
const FAR_POSE_RANGE := 76.0
const DISTANT_THINK_RANGE := 90.0
const DISTANT_DECISION_PERIOD := 0.35
var _move_dir: Vector3 = Vector3.ZERO
var _move_speed: float = 0.0
var _death_t: float = 0.0
var _attack_anim_t: float = 0.0

# Client visuals.
var _visuals: CreatureVisuals
## Host-side render smoothing: the visuals hang off this pivot, offset back along the last tick.
var _pivot: Node3D
var _tick_prev_pos: Vector3 = Vector3.ZERO
var _tick_cur_pos: Vector3 = Vector3.ZERO
var _tick_prev_yaw: float = 0.0
var _tick_cur_yaw: float = 0.0
var _sounds: CreatureSounds
var _body: StaticBody3D
var _interactable: Interactable
var _anim_clock: float = 0.0
var _flash: float = 0.0
var _seen_hit_seq: int = 0
var _death_progress: float = 0.0
## Client: size-based draw distance from the graphics preset (DetailCulling; 0 = always drawn). Beyond
## it (plus ANIMATE_MARGIN) the creature is invisible, so its per-frame pose update is skipped.
var _draw_distance: float = 0.0


func p(key: String, fallback: float = 0.0) -> float:
	return float(def.params.get(key, fallback))


func life_scale() -> float:
	return YOUNG_SCALE if nest_slot==1 else 1.0


func _ready() -> void:
	world = World.of(self)
	service = world.creatures
	set_multiplayer_authority(1)
	_seen_hit_seq = hit_seq
	_build_collider()
	_build_sync()
	_visuals = CreatureVisuals.new()
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	add_child(_pivot)
	var mount := _pivot
	if nest_slot==1:
		mount = Node3D.new()
		mount.scale = Vector3.ONE*life_scale()
		_pivot.add_child(mount)
	mount.add_child(_visuals.build(def.behaviour, float(entity_id) * 1.7, def.id, CreatureModel.path_for(def.id, def.params)))
	if _visuals.get_shape() != null:
		_visuals.get_shape().hover = float(def.params.get("hover", 0.0))*life_scale()
		_visuals.get_shape().use_environment(world.environment)
	if world.environment != null and world.wants_visuals():
		_visuals.set_region(world.environment.get_biome_id(home.x,home.z))
		if nest_slot==1:
			_visuals.juvenile_coat()
		if nest_slot>=0:
			service.watch_nursery(self)
	_follow_graphics()
	_snap_ticks()
	_sounds = CreatureSounds.new(self)
	rng.seed = entity_id * 7919 + 13
	if world.is_server():
		brain = CreatureBrain.for_behaviour(def.behaviour)
		brain.start(self)


## Size-based draw distance (DetailCulling) that follows the graphics preset; client look only.
func _follow_graphics() -> void:
	var env := world.environment
	if env == null or not world.wants_visuals():
		return
	env.graphics_applied.connect(_apply_graphics)
	if env.graphics != null:
		_apply_graphics(env.graphics)


func _apply_graphics(data: GraphicsPresetData) -> void:
	var roots: Array[Node] = [_pivot]
	_draw_distance = DetailCulling.apply(roots, data)


static func pose_interval(distance_squared: float) -> float:
	if distance_squared >= FAR_POSE_RANGE*FAR_POSE_RANGE:
		return 1.0/10.0
	if distance_squared >= MID_POSE_RANGE*MID_POSE_RANGE:
		return 1.0/24.0
	return 0.0


func _pose_due(delta: float) -> bool:
	_pose_time += delta
	if anim == CreatureAI.Anim.DEAD or _flash > 0.0:
		return true
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return true
	var dist := cam.global_position.distance_squared_to(global_position)
	var reach := _draw_distance + ANIMATE_MARGIN
	if _draw_distance > 0.0 and dist > reach*reach:
		_pose_time = 0.0
		_last_pose = -1
		return false
	return anim != _last_pose or _pose_time >= pose_interval(dist)


func _build_collider() -> void:
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.collision_layer = COLLISION_LAYER_CREATURE
	_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	if def.params.has("collider_radius") or (def.behaviour == GRAZER and not def.params.has("collider_h")):
		var sph := SphereShape3D.new()
		sph.radius = p("collider_radius", BASE_COLLIDER_RADIUS)*life_scale()
		cs.shape = sph
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(p("collider_w", STALKER_BOX.x), p("collider_h", STALKER_BOX.y), p("collider_d", STALKER_BOX.z))
		cs.shape = box
		cs.position.y = p("collider_y", 0.0)
	_body.add_child(cs)
	add_child(_body)
	_interactable = Interactable.new()
	_interactable.name = "Interactable"
	_interactable.use_prompt = ATTACK_PROMPT
	_interactable.target_id = entity_id
	_interactable.used.connect(_on_used)
	add_child(_interactable)
	if Content.get_scannable("bio_"+def.id) != null:
		var subject := Scannable.new()
		subject.scannable_id = "bio_"+def.id
		subject.instance_key = UnlockService.WILD_PREFIX+str(entity_id)
		add_child(subject)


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


func get_visuals() -> CreatureVisuals:
	return _visuals


# --- Client: interpolation + visuals ----------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null:
		return
	if not world.is_server():
		var k := clampf(SMOOTH_RATE * delta, 0.0, 1.0)
		position = position.lerp(net_pos, k)
		rotation.y = lerp_angle(rotation.y, net_yaw, k)
	else:
		_smooth_pivot()
	if hit_seq != _seen_hit_seq:
		_seen_hit_seq = hit_seq
		_flash = FLASH_TIME
		_sounds.on_hit()
	_sounds.update(delta, anim)
	_flash = maxf(0.0, _flash - delta)
	if anim == CreatureAI.Anim.DEAD:
		_death_progress = minf(1.0, _death_progress + delta / maxf(p("death_time", 1.5), 0.1))
	# A disguised ambusher shows the prompt of what it pretends to be.
	_interactable.use_prompt = str(def.params.get("hidden_prompt", ATTACK_PROMPT)) \
		if anim == CreatureAI.Anim.HIDDEN else ATTACK_PROMPT
	_anim_clock += delta
	if not _pose_due(delta):
		return
	_visuals.animate(_anim_clock, anim, _lure_night(), _flash / FLASH_TIME, _death_progress, _pose_time)
	_last_pose = anim
	_pose_time = 0.0


func _physics_process(_delta: float) -> void:
	if world == null or not world.is_server():
		return
	if position.distance_to(_tick_cur_pos) > VISUAL_SNAP_DISTANCE:
		_snap_ticks()
		return
	_tick_prev_pos = _tick_cur_pos
	_tick_prev_yaw = _tick_cur_yaw
	_tick_cur_pos = position
	_tick_cur_yaw = rotation.y


func _snap_ticks() -> void:
	_tick_prev_pos = position
	_tick_cur_pos = position
	_tick_prev_yaw = rotation.y
	_tick_cur_yaw = rotation.y


## Draws the model between the last two physics ticks (the node itself moves in 60 Hz steps).
func _smooth_pivot() -> void:
	if _pivot == null:
		return
	var f := Engine.get_physics_interpolation_fraction()
	var draw_pos := _tick_prev_pos.lerp(_tick_cur_pos, f)
	var draw_yaw := lerp_angle(_tick_prev_yaw, _tick_cur_yaw, f)
	if draw_pos.distance_to(position) > VISUAL_SNAP_DISTANCE:
		_snap_ticks()
		draw_pos = position
		draw_yaw = rotation.y
	var local := Basis(Vector3.UP, rotation.y).inverse() * (draw_pos - position)
	_pivot.transform = Transform3D(Basis(Vector3.UP, angle_difference(rotation.y, draw_yaw)), local)


## Hunted herds carry their lures dark (WorldChanges).
func _lure_night() -> float:
	return DARK_LURE if def.id == CreatureService.GRAZER and world.story != null and world.story.wildlife().has("dark") else _night_amount()


## 0 by day .. 1 at night, ramping through twilight (presentation only).
func _night_amount() -> float:
	var night := 0.0
	if world.time_service and world.time_service.is_night():
		night = 1.0
	if world.environment != null and world.environment.has_method("get_sun_direction"):
		var sun: Vector3 = world.environment.get_sun_direction()
		night = maxf(night, 1.0 - smoothstep(TWILIGHT_SUN_LOW, TWILIGHT_SUN_HIGH, sun.y))
	return night


# --- Server: AI -------------------------------------------------------------------------------------

## One server step. Decisions at `decision_interval`; movement every call.
## Use all players on the host. Stagger checks so herds do not all update on the same tick.
func update_interest(delta: float,players: Array) -> void:
	_range_timer -= delta
	if _range_timer > 0.0:
		return
	_range_timer = 0.16 + float(entity_id % 11)*0.01
	_distant = not players.is_empty()
	for player: Player in players:
		var offset := player.global_position-global_position
		if offset.x*offset.x + offset.z*offset.z < DISTANT_THINK_RANGE*DISTANT_THINK_RANGE:
			_distant = false
			break


func decision_period(normal: float) -> float:
	if _distant and target_key.is_empty() and _attack_anim_t <= 0.0 and attack_cd <= 0.0:
		return maxf(normal,DISTANT_DECISION_PERIOD)
	return normal


func server_step(delta: float) -> void:
	if dead:
		_death_t -= delta
		if _death_t <= 0.0:
			service.server_remove(entity_id)
		return
	state_time += delta
	attack_cd = maxf(0.0, attack_cd - delta)
	_hush_t = maxf(0.0, _hush_t - delta)
	brain.tick(self, delta)
	_decide_t += delta
	if _decide_t >= decision_period(p("decision_interval",0.1)):
		var dt := _decide_t
		_decide_t = 0.0
		if _hush_t <= 0.0 or not brain.listens(self, _hush_at):
			brain.decide(self, dt)
		if not is_inside_tree() or is_queued_for_deletion():
			return
	_apply_move(delta)
	_attack_anim_t = maxf(0.0, _attack_anim_t - delta)
	if _attack_anim_t > 0.0:
		anim = CreatureAI.Anim.ATTACK
	net_pos = position
	net_yaw = rotation.y


func enter_state(s: int) -> void:
	state = s
	state_time = 0.0


## Server: bite a player or creature snapshot (melee). Damage defaults to `def.damage`.
func bite(target: Dictionary, amount: float = -1.0) -> void:
	attack_cd = def.attack_interval
	_attack_anim_t = ATTACK_ANIM_TIME
	anim = CreatureAI.Anim.ATTACK
	var dmg := def.damage if amount < 0.0 else amount
	if target.has("entity"):
		service.server_damage(int(target["entity"]), dmg, "")
	elif str(target.get("key", "")) != "":
		service.server_creature_bite(self, str(target["key"]), dmg)


## Server: something vast sounded at `from`; hold still and listen for `seconds` (CreatureBrain.listens).
func hush(from: Vector3, seconds: float) -> void:
	_hush_at = from
	_hush_t = maxf(_hush_t, seconds)


## Called by the service when hurt.
func server_on_hurt(attacker_key: String, attacker_pos: Vector3) -> void:
	_hush_t = 0.0
	if attacker_key != "":
		last_attacker = attacker_key
	brain.on_hurt(self, attacker_key, attacker_pos)
	var away := -CreatureAI.dir_xz(position, attacker_pos)
	if away != Vector3.ZERO:
		var kb := p("knockback", 0.0)
		var np := position + away * kb
		if kb > 0.0 and can_stand(np):
			position = Vector3(np.x, ground_y(np), np.z)
			net_pos = position


func server_die() -> void:
	dead = true
	anim = CreatureAI.Anim.DEAD
	_death_t = p("death_time", 1.5)
	_move_speed = 0.0
	_body.collision_layer = 0


# Movement ---------------------------------------------------------------------------------------------

func set_move(dir: Vector3, speed: float, a: int) -> void:
	_move_dir = dir
	if dir == Vector3.ZERO or speed <= 0.0:
		_move_speed = 0.0
		# Standing still never shows a gait; poses (crouch, hidden, flinch...) stay.
		anim = CreatureAI.Anim.IDLE if a == CreatureAI.Anim.WALK or a == CreatureAI.Anim.RUN else a
		return
	_move_speed = speed
	anim = a


## Stand still facing `toward` (flat), with anim `a`.
func hold(toward: Vector3, a: int) -> void:
	set_move(Vector3.ZERO, 0.0, a)
	var d := CreatureAI.dir_xz(position, toward)
	if d != Vector3.ZERO:
		rotation.y = atan2(-d.x, -d.z)


func is_moving() -> bool:
	return _move_speed > 0.0


func ground_y(pos: Vector3) -> float:
	return world.get_height(pos.x, pos.z) + p("hover", 0.5)*life_scale()


func can_stand(pos: Vector3) -> bool:
	var half := world.environment.get_world_size() * 0.5 - BOUNDS_MARGIN
	if absf(pos.x) > half or absf(pos.z) > half:
		return false
	# Giants walk round what the story put there; one that already stands in it may leave.
	if float(def.params.get("body_radius", 0.0)) >= StorySites.BIG_BODY and world.story != null:
		for spot: Vector3 in world.story.story_circles():
			var gap := spot.z + float(def.params["body_radius"])
			var d := Vector2(pos.x - spot.x, pos.z - spot.y).length()
			if d < gap and d < Vector2(position.x - spot.x, position.z - spot.y).length():
				return false
	if def.params.has("avoid_shelter"):
		# Light-lovers (glimmer swarms) only keep out of bases; everyone else also shuns lamp light.
		var blocked := world.is_sheltered(pos) if def.params.has("light_ok") else world.is_safe_from_creatures(pos)
		if blocked:
			return false
	return true


## Pick the first direction near `desired` that is free (slope, shelter, obstacle ray).
func steer(desired: Vector3) -> Vector3:
	if desired == Vector3.ZERO:
		return Vector3.ZERO
	for a in STEER_ANGLES:
		var d := desired.rotated(Vector3.UP, a)
		if _dir_ok(d):
			return d
	return Vector3.ZERO


## Nothing solid within `reach` metres ahead: a leap must not carry its body through a wall.
func can_leap(dir: Vector3, reach: float) -> bool:
	if not can_stand(position + dir):
		return false
	if not is_inside_tree():
		return true
	var from := position + Vector3.UP * p("leap_ray_height", 0.5)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, OBSTACLE_MASK)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func pick_wander_point(radius: float, center: Vector3 = Vector3.INF) -> Vector3:
	var c := home if center == Vector3.INF else center
	var a := rng.randf() * TAU
	var r := rng.randf_range(radius * 0.3, radius)
	return c + Vector3(cos(a) * r, 0, sin(a) * r)


func _dir_ok(d: Vector3) -> bool:
	var look := position + d * p("lookahead", 1.5)
	if not can_stand(look):
		return false
	var slope := absf(world.get_height(look.x, look.z) - world.get_height(position.x, position.z)) / p("lookahead", 1.5)
	if slope > p("max_slope", 0.8):
		return false
	if is_inside_tree() and p("ray_dist", 2.5) > 0.0:
		var space := get_world_3d().direct_space_state
		var from := position + Vector3.UP * p("ray_height", 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, from + d * p("ray_dist", 2.5), OBSTACLE_MASK)
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _apply_move(delta: float) -> void:
	if _move_speed > 0.0 and _move_dir != Vector3.ZERO:
		var np := position + _move_dir * _move_speed * delta
		if can_stand(np):
			position = Vector3(np.x, ground_y(np), np.z)
		var target_yaw := atan2(-_move_dir.x, -_move_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(p("turn_rate", 5.0) * delta, 0.0, 1.0))
	else:
		position.y = lerpf(position.y, ground_y(position), clampf(delta * SETTLE_RATE, 0.0, 1.0))
