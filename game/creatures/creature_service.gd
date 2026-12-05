class_name CreatureService
extends WorldService
## Creature spawning (by time of day), server-side AI, damage and loot.
## OWNER: agent G (creatures).
##
## Creatures are replicated with a spawner (world.make_entity_container) and a
## MultiplayerSynchronizer (server authority) for position/rotation/animation state.
## Attacks on players go through world.survival.server_damage(player_key, amount, "creature").

signal creature_died(entity_id: int, creature_id: String)
## Server: a creature bit a player (emitted right before SurvivalService damage; also useful for HUD/audio).
signal creature_attacked(entity_id: int, player_key: String, amount: float)

const CREATURE_CAUSE: String = "creature"

## Server AI + director on/off (tests turn it off and step creatures by hand).
@export var ai_enabled: bool = true
## Seconds between population-director passes.
@export var director_interval: float = 3.0
## Creatures farther than this from every player are removed.
@export var despawn_distance: float = 150.0
## No spawns within this distance of the pod.
@export var pod_safe_radius: float = 30.0
## Hard cap on live creatures.
@export var max_creatures: int = 24
@export var spawn_attempts: int = 8
@export var spawn_margin: float = 20.0
## Melee reach (player chest to creature center, plus the creature's body radius).
@export var melee_range: float = 3.0
@export var player_chest_height: float = 1.0
@export var fist_damage: float = 2.0
@export var min_damage: float = 2.0
@export var attack_cooldown: float = 0.4
## Player snapshot refresh period (seconds).
@export var snapshot_interval: float = 0.1

var container: Node3D
var _creatures: Dictionary = {}   # entity_id -> Creature
var _director_t: float = 0.0
var _snapshots: Array = []
var _snap_msec: int = -100000
var _last_pos: Dictionary = {}    # player_key -> Vector3
var _speeds: Dictionary = {}      # player_key -> float
var _last_attack: Dictionary = {} # player_key -> msec
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	container = world.make_entity_container("Creatures", _spawn_creature)
	_rng.randomize()


# --- Persistence ------------------------------------------------------------------------------------

func get_save_key() -> String:
	return "creatures"


## Only creatures whose def sets params.persist (drifters); stalkers simply respawn at night.
func serialize() -> Dictionary:
	var list: Array = []
	for c: Creature in _live():
		if int(c.def.params.get("persist", 0)) == 0:
			continue
		list.append({"id": c.entity_id, "def": c.def.id, "pos": Codec.v3(c.position), "yaw": c.rotation.y, "hp": c.health})
	return {"creatures": list}


func deserialize(data: Dictionary) -> void:
	for d: Variant in data.get("creatures", []):
		var e: Dictionary = d
		var def := Content.get_creature(str(e.get("def", "")))
		if def == null:
			continue
		var pos := Codec.to_v3(e.get("pos"))
		_spawn(def, int(e.get("id", 0)), pos, float(e.get("yaw", 0.0)), float(e.get("hp", def.max_health)))


# --- Spawn / replication ----------------------------------------------------------------------------

## Runs on every peer (MultiplayerSpawner spawn_function).
func _spawn_creature(data: Dictionary) -> Node:
	var c := Creature.new()
	c.def = Content.get_creature(str(data["def"]))
	c.entity_id = int(data["id"])
	c.name = "C%d" % c.entity_id
	c.position = data["pos"]
	c.rotation.y = float(data.get("yaw", 0.0))
	c.net_pos = c.position
	c.net_yaw = c.rotation.y
	c.health = float(data.get("hp", c.def.max_health))
	return c


func _spawn(def: CreatureDef, id: int, pos: Vector3, yaw: float, hp: float) -> Creature:
	var spawner: MultiplayerSpawner = container.get_meta("spawner")
	var c := spawner.spawn({"id": id, "def": def.id, "pos": pos, "yaw": yaw, "hp": hp}) as Creature
	if c:
		_creatures[id] = c
	return c


## Server: spawn a creature on the terrain at pos.x/z. Returns entity id (0 on failure).
func server_spawn(creature_id: String, pos: Vector3) -> int:
	if not is_server():
		return 0
	var def := Content.get_creature(creature_id)
	if def == null:
		return 0
	var ground := Vector3(pos.x, world.get_height(pos.x, pos.z) + float(def.params.get("hover", 0.5)), pos.z)
	var id := world.new_entity_id()
	_spawn(def, id, ground, _rng.randf() * TAU, def.max_health)
	return id


## Server: remove a creature without loot (despawn).
func server_remove(entity_id: int) -> void:
	var c: Creature = _creatures.get(entity_id)
	_creatures.erase(entity_id)
	if c and is_instance_valid(c) and not c.is_queued_for_deletion():
		c.queue_free()


func get_creature_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if container:
		for n: Node in container.get_children():
			if n is Creature and not n.is_queued_for_deletion():
				out.append(n)
	return out


func get_creature(entity_id: int) -> Creature:
	if container == null:
		return null
	var c := container.get_node_or_null("C%d" % entity_id) as Creature
	return c if c and not c.is_queued_for_deletion() else null


func _live() -> Array[Creature]:
	var out: Array[Creature] = []
	for id: int in _creatures.keys():
		var c: Creature = _creatures[id]
		if is_instance_valid(c) and not c.is_queued_for_deletion() and c.is_alive():
			out.append(c)
	return out


# --- Combat -----------------------------------------------------------------------------------------

## Client: melee hit on a creature with the held item ("" = fists).
func request_attack(entity_id: int, item_id: String) -> void:
	_srv_attack.rpc_id(1, entity_id, item_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_attack(entity_id: int, item_id: String) -> void:
	if not is_server():
		return
	var key := sender_key()
	if key == "":
		return
	var c := get_creature(entity_id)
	var player := world.players.get_player_by_key(key)
	if c == null or not c.is_alive() or player == null or world.survival.is_dead(key):
		return
	var reach := melee_range + float(c.def.params.get("body_radius", 0.0))
	if (player.global_position + Vector3.UP * player_chest_height).distance_to(c.global_position) > reach:
		return
	var dmg := fist_damage
	if item_id != "":
		var item := Content.get_item(item_id)
		var inv := world.inventory.get_player_inventory(key)
		if item == null or inv == null or inv.count_of(item_id) <= 0:
			return
		dmg = maxf(min_damage, item.damage)
	var now := Time.get_ticks_msec()
	if now - int(_last_attack.get(key, -100000)) < int(attack_cooldown * 1000.0):
		return
	_last_attack[key] = now
	server_damage(entity_id, dmg, key)


## Server: damage a creature. source_key = attacking player ("" for environment).
func server_damage(entity_id: int, amount: float, source_key: String = "") -> void:
	if not is_server():
		return
	var c := get_creature(entity_id)
	if c == null or not c.is_alive() or amount <= 0.0:
		return
	c.health = maxf(0.0, c.health - amount)
	c.hit_seq += 1
	var attacker := world.players.get_player_by_key(source_key) if source_key != "" else null
	c.server_on_hurt(source_key, attacker.global_position if attacker else c.position)
	if c.health <= 0.0:
		_kill(c, source_key)


func _kill(c: Creature, killer_key: String) -> void:
	c.server_die()
	if killer_key != "":
		for item_id: String in c.def.drops:
			world.inventory.server_give(killer_key, item_id, int(c.def.drops[item_id]))
	creature_died.emit(c.entity_id, c.def.id)
	# The dead node stays registered for its death animation; it frees itself via server_remove.


## Called by a stalker when it bites a player.
func server_creature_bite(c: Creature, player_key: String, amount: float) -> void:
	var dmg := world.survival.creature_damage(amount)
	creature_attacked.emit(c.entity_id, player_key, dmg)
	world.survival.server_damage(player_key, dmg, CREATURE_CAUSE)


# --- Player snapshots (for AI) ----------------------------------------------------------------------

func is_night() -> bool:
	return world.time_service != null and world.time_service.is_night()


## Stalkers spawn and hunt at night and in dust storms (day spawners hide while it lasts).
func is_hunting_time() -> bool:
	return is_night() or (world.time_service != null and world.time_service.is_storm())


## [{key, pos, sheltered, dead, speed}] for every player; cached for `snapshot_interval` while AI runs.
func get_player_snapshots() -> Array:
	var now := Time.get_ticks_msec()
	var dt := float(now - _snap_msec) / 1000.0
	if ai_enabled and dt < snapshot_interval:
		return _snapshots
	var out: Array = []
	for p: Player in world.players.get_all_players():
		var pos := p.global_position
		if _last_pos.has(p.player_key) and dt >= snapshot_interval and dt < 1.0:
			_speeds[p.player_key] = Vector2(pos.x - _last_pos[p.player_key].x, pos.z - _last_pos[p.player_key].z).length() / dt
		_last_pos[p.player_key] = pos
		out.append({
			"key": p.player_key, "pos": pos, "sheltered": world.is_safe_from_creatures(pos),
			"dead": world.survival.is_dead(p.player_key), "speed": float(_speeds.get(p.player_key, 0.0)),
		})
	_snapshots = out
	_snap_msec = now
	return out


func nearest_player_pos(pos: Vector3) -> Vector3:
	var best := pos
	var best_d := INF
	for p: Player in world.players.get_all_players():
		var d := CreatureAI.flat_dist(pos, p.global_position)
		if d < best_d:
			best_d = d
			best = p.global_position
	return best


# --- Server loop + population director --------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not ai_enabled or not is_server() or world == null or not world.is_configured():
		return
	for c: Creature in get_creature_nodes():
		c.server_step(delta)
	_director_t += delta
	if _director_t >= director_interval:
		_director_t = 0.0
		server_director_tick()


## One population pass: despawn far creatures, dawn retreat, spawn up to each def's quota.
func server_director_tick() -> void:
	if not is_server():
		return
	var players := world.players.get_all_players()
	var positions: Array = []
	for p: Player in players:
		positions.append(p.global_position)
	var night := is_hunting_time()
	var counts: Dictionary = {}
	for c: Creature in _live():
		if CreatureAI.should_despawn_far(c.position, positions, despawn_distance):
			server_remove(c.entity_id)
			continue
		counts[c.def.id] = int(counts.get(c.def.id, 0)) + 1
	if positions.is_empty():
		return
	var total := _live().size()
	for def: CreatureDef in Content.creatures.values():
		if not CreatureAI.spawn_time_ok(str(def.spawn.get("time", "any")), night):
			continue
		var cap := CreatureAI.max_alive_for(def.spawn, def.params, positions.size())
		var batch := int(def.params.get("spawn_batch", 1))
		while batch > 0 and int(counts.get(def.id, 0)) < cap and total < max_creatures:
			batch -= 1
			var pos := _find_spawn_pos(def, positions)
			if pos == Vector3.INF:
				continue
			var id := server_spawn(def.id, pos)
			if id != 0:
				counts[def.id] = int(counts.get(def.id, 0)) + 1
				total += 1


func _find_spawn_pos(def: CreatureDef, positions: Array) -> Vector3:
	var min_d := float(def.spawn.get("min_dist_from_players", 30.0))
	var max_d := float(def.params.get("spawn_max_dist", min_d + 20.0))
	var half := world.environment.get_world_size() * 0.5 - spawn_margin
	var pod := world.environment.get_poi("pod")
	var poi_name := str(def.params.get("poi", ""))
	for i in spawn_attempts:
		var center: Vector3 = positions[_rng.randi() % positions.size()]
		var lo := min_d
		var hi := max_d
		if poi_name != "" and _rng.randf() < float(def.params.get("poi_bias", 0.0)):
			center = world.environment.get_poi(poi_name)
			lo = 0.0
			hi = float(def.params.get("poi_radius", 30.0))
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(lo, hi)
		var pos := Vector3(center.x + cos(a) * r, 0.0, center.z + sin(a) * r)
		pos.y = world.get_height(pos.x, pos.z)
		if CreatureAI.is_valid_spawn_pos(pos, positions, pod, min_d, despawn_distance * 0.9, pod_safe_radius,
				world.is_safe_from_creatures(pos), half):
			return pos
	return Vector3.INF
