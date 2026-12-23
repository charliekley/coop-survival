class_name CreatureService
extends WorldService
## Creature spawning (by biome, time of day and caps), server-side AI, damage and loot.
## OWNER: agent G (creatures).
##
## Creatures are replicated with a spawner (world.make_entity_container) and a
## MultiplayerSynchronizer (server authority) for position/rotation/animation state.
## Attacks on players go through world.survival.server_damage(player_key, amount, "creature").

signal creature_died(entity_id: int, creature_id: String)
## Server: a creature bit a player (emitted right before SurvivalService damage; also useful for HUD/audio).
signal creature_attacked(entity_id: int, player_key: String, amount: float)
## Server: a creature (glimmer swarm) drained `amount` of a player's suit oxygen.
signal player_drained(entity_id: int, player_key: String, amount: float)
## Client (the drained player's own machine): show this warning.
signal drain_warned(text: String)

const CREATURE_CAUSE: String = "creature"
## Most that worn gear (stat "hush") can take off a stalker's notice range.
const MAX_HUSH := 0.6
const GRAZER: String = "lantern_grazer"
const STALKER: String = "stalker"
const DRAIN_WARNING: String = "A %s is draining your suit's oxygen! Swat it away."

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
## Seconds between "draining your oxygen" warnings to the same player.
@export var drain_warning_cooldown: float = 6.0
@export var spawn_attempts: int = 8
## Tries per herd follower to find a spot in the def's biomes near its leader.
@export var follower_attempts: int = 6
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
## The Cradleback beyond the rim (fixed name "Horizon"; saved under "giant" in this service's data).
var giant: HorizonGiant
var _creatures: Dictionary = {}   # entity_id -> Creature
var _director_t: float = 0.0
var _snapshots: Array = []
var _snap_msec: int = -100000
var _creature_snaps: Array = []
var _creature_snap_msec: int = -100000
var _last_pos: Dictionary = {}    # player_key -> Vector3
var _speeds: Dictionary = {}      # player_key -> float
var _last_attack: Dictionary = {} # player_key -> msec
var _rng := RandomNumberGenerator.new()


## def id -> its spawn rule / params as the story changed them (StoryService.wildlife()); see spawn_rule().
var _rules: Dictionary = {}
var _tempers: Dictionary = {}

var _drain_warned_at: Dictionary = {}  # player_key -> seconds of the last drain warning (server)

func _ready() -> void:
	container = world.make_entity_container("Creatures", _spawn_creature)
	_rng.randomize()
	giant = HorizonGiant.new()
	giant.name = "Horizon"
	giant.setup(self)
	add_child(giant)


func on_world_configured() -> void:
	if world.story != null and not world.story.wildlife_changed.is_connected(_forget_rules):
		world.story.wildlife_changed.connect(_forget_rules)


func _forget_rules() -> void:
	_rules.clear()
	_tempers.clear()


## Where a creature may live now: its def's spawn rule, widened by what the story did.
func spawn_rule(def: CreatureDef) -> Dictionary:
	if not _rules.has(def.id):
		var rule := def.spawn
		if def.id == GRAZER and world.story != null and bool(world.story.wildlife().get("grove", false)):
			rule = def.spawn.duplicate(true)
			(rule["biomes"] as Array).append("grove")
		_rules[def.id] = rule
	return _rules[def.id]


## A grazer's params with its fear of people as the story left it.
func temper(def: CreatureDef) -> Dictionary:
	if not _tempers.has(def.id):
		var p := def.params
		var k := float(world.story.wildlife().get("flee", 1.0)) if world.story != null else 1.0
		if k != 1.0:
			p = def.params.duplicate()
			for key: String in ["panic_range", "sprint_flee_range"]:
				if p.has(key):
					p[key] = float(p[key]) * k
		_tempers[def.id] = p
	return _tempers[def.id]


## How many of a creature may be alive at once for this many players, after what the story did.
func alive_cap(def: CreatureDef, player_count: int) -> int:
	var cap := CreatureAI.max_alive_for(def.spawn, def.params, player_count)
	if world.story == null:
		return cap
	var wild := world.story.wildlife()
	if def.id == GRAZER:
		return maxi(1, roundi(cap * float(wild.get("grazer_share", 1.0)))) + int(wild.get("grazers", 0))
	return cap + (int(wild.get("stalkers", 0)) if def.id == STALKER else 0)


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		giant.send_snapshot(info.peer_id)


# --- Persistence ------------------------------------------------------------------------------------

func get_save_key() -> String:
	return "creatures"


## Only creatures whose def sets params.persist (drifters, lantern grazers); predators respawn.
## "leader" (herd leader id) is optional: saves without it load as leaderless.
func serialize() -> Dictionary:
	var list: Array = []
	for c: Creature in _live():
		if int(c.def.params.get("persist", 0)) == 0:
			continue
		var e := {"id": c.entity_id, "def": c.def.id, "pos": Codec.v3(c.position), "yaw": c.rotation.y, "hp": c.health}
		if c.nest_slot >= 0:
			e["nest"] = Codec.v3(c.home)
			e["slot"] = c.nest_slot
		if c.leader_id != 0:
			e["leader"] = c.leader_id
		list.append(e)
	return {"creatures": list, "giant": giant.serialize()}


func deserialize(data: Dictionary) -> void:
	giant.deserialize(data.get("giant"))
	for d: Variant in data.get("creatures", []):
		var e: Dictionary = d
		var def := Content.get_creature(str(e.get("def", "")))
		if def == null:
			continue
		var pos := Codec.to_v3(e.get("pos"))
		var nest := Codec.to_v3(e.nest) if e.has("nest") else pos
		_spawn(def, int(e.get("id",0)), pos, float(e.get("yaw",0.0)), float(e.get("hp",def.max_health)),
			int(e.get("leader",0)), nest, int(e.get("slot",-1)))


# --- Spawn / replication ----------------------------------------------------------------------------

## Runs on every peer (MultiplayerSpawner spawn_function).
func _spawn_creature(data: Dictionary) -> Node:
	var c := Creature.new()
	c.def = Content.get_creature(str(data["def"]))
	c.entity_id = int(data["id"])
	c.name = "C%d" % c.entity_id
	c.position = data["pos"]
	c.leader_id = int(data.get("leader",0))
	c.nest_slot = int(data.get("slot",-1))
	c.home = data.get("nest",c.position)
	c.rotation.y = float(data.get("yaw", 0.0))
	c.net_pos = c.position
	c.net_yaw = c.rotation.y
	c.health = float(data.get("hp", c.def.max_health))
	return c


func _spawn(def: CreatureDef, id: int, pos: Vector3, yaw: float, hp: float, leader := 0, nest := Vector3.INF, slot := -1) -> Creature:
	var spawner: MultiplayerSpawner = container.get_meta("spawner")
	var c := spawner.spawn({"id": id, "def": def.id, "pos": pos, "yaw": yaw, "hp": hp, "leader":leader, "nest":pos if not nest.is_finite() else nest, "slot":slot}) as Creature
	if c:
		_creatures[id] = c
	return c


## Server: spawn a creature on the terrain at pos.x/z. Returns entity id (0 on failure).
func server_spawn(creature_id: String, pos: Vector3, leader := 0, nest := Vector3.INF, slot := -1) -> int:
	if not is_server():
		return 0
	var def := Content.get_creature(creature_id)
	if def == null:
		return 0
	var ground := Vector3(pos.x, world.get_height(pos.x, pos.z) + float(def.params.get("hover", 0.5)), pos.z)
	if slot==1:
		ground.y -= float(def.params.get("hover",.45))*(1.-Creature.YOUNG_SCALE)
	var id := world.new_entity_id()
	_spawn(def, id, ground, _rng.randf() * TAU, def.max_health, leader, nest, slot)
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


## Server: a swarm drains a player's suit oxygen (mild harm: never touches health directly).
func server_drain(c: Creature, player_key: String, amount: float) -> void:
	if not is_server() or amount <= 0.0 or DroneService.is_drone_key(player_key) or world.survival.is_dead(player_key):
		return
	player_drained.emit(c.entity_id, player_key, amount)
	world.survival.server_apply_effects(player_key, {"oxygen": -amount})
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_drain_warned_at.get(player_key, -INF)) < drain_warning_cooldown:
		return
	_drain_warned_at[player_key] = now
	var text := DRAIN_WARNING % c.def.display_name.to_lower()
	var peer := peer_for_key(player_key)
	if peer == multiplayer.get_unique_id():
		_warn_drain(text)
	elif peer > 0:
		_cl_warn_drain.rpc_id(peer, text)


@rpc("authority", "call_remote", "reliable")
func _cl_warn_drain(text: String) -> void:
	_warn_drain(text)


func _warn_drain(text: String) -> void:
	drain_warned.emit(text)
	world.request_ui("message", {"text": text})


## Called by a creature when it bites (or stomps) a player.
func server_creature_bite(c: Creature, player_key: String, amount: float) -> void:
	if DroneService.is_drone_key(player_key):
		world.power.drones.server_struck(player_key, c.global_position)
		return
	amount = world.power.vehicles.absorb_bite(player_key, amount, c.global_position)
	if amount <= 0.0:
		return
	var dmg := world.survival.creature_damage(amount, player_key)
	creature_attacked.emit(c.entity_id, player_key, dmg)
	world.survival.server_damage(player_key, dmg, CREATURE_CAUSE)


# --- Player snapshots (for AI) ----------------------------------------------------------------------

func is_night() -> bool:
	return world.time_service != null and world.time_service.is_night()


## Stalkers spawn and hunt at night and in dust storms (day spawners hide while it lasts).
func is_hunting_time() -> bool:
	return is_night() or (world.time_service != null and world.time_service.is_storm())


## Is the creature's spawn time window ("time" + optional "window") open right now?
func in_time_window(def: CreatureDef) -> bool:
	var t := world.time_service.get_time_of_day() if world.time_service else 0.5
	return CreatureAI.spawn_window_ok(def.spawn, is_hunting_time(), t)


## Biome id at a position ("" without an environment).
func biome_at(pos: Vector3) -> String:
	if world.environment == null or not world.environment.has_method("get_biome_id"):
		return ""
	return world.environment.get_biome_id(pos.x, pos.z)


## The key a creature hunts a snapshot by: the player key, or "c<entity>" for a creature; "" for {}.
static func snapshot_key(snap: Dictionary) -> String:
	if snap.is_empty():
		return ""
	if snap.has("entity"):
		return "c%d" % int(snap["entity"])
	return str(snap.get("key", ""))


## Entity ids of the live pack hunters (`params.pack_tactics`) currently after `target_key`.
func hunters_of(target_key: String) -> Array:
	var out: Array = []
	if target_key == "":
		return out
	for c: Creature in _live():
		if c.target_key == target_key and c.def.params.has("pack_tactics"):
			out.append(c.entity_id)
	return out


## [{entity, def, pos, prey, predator, glow}] for every live creature (the AI's view of the others);
## cached like the player snapshots. Flags come from params `prey` / `predator` / `glow`.
func get_creature_snapshots() -> Array:
	var now := Time.get_ticks_msec()
	if ai_enabled and float(now - _creature_snap_msec) / 1000.0 < snapshot_interval:
		return _creature_snaps
	var out: Array = []
	for c: Creature in _live():
		out.append({
			"entity": c.entity_id, "def": c.def.id, "pos": c.position, "key": "",
			"alarm": c.alarm_source, "calling": c.alarm_source != Vector3.INF,
			"prey": c.def.params.has("prey"), "predator": c.def.params.has("predator"), "glow": c.def.params.has("glow"),
		})
	_creature_snaps = out
	_creature_snap_msec = now
	return out


## [{key, pos, sheltered, dead, speed, yaw, pitch, flashlight, sight}] for every player; cached for
## `snapshot_interval` while AI runs. Yaw, head pitch and the flashlight replicate from the owning client.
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
			"key": p.player_key, "pos": pos, "sheltered": world.is_safe_from_creatures(pos) or world.power.vehicles.is_left_alone(p.player_key),
			"dead": world.survival.is_dead(p.player_key), "speed": float(_speeds.get(p.player_key, 0.0)),
			"yaw": p.rotation.y, "pitch": p.head_pitch, "flashlight": p.flashlight_on,
			"sight": (world.time_service.weather.sight_at(pos) if world.time_service != null else 1.0) \
				* (1.0 - clampf(world.inventory.get_equipment_stat(p.player_key, "hush"), 0.0, MAX_HUSH)) \
				* world.power.vehicles.noise_of(p.player_key),
		})
	out.append_array(world.power.drones.creature_snapshots())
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
	var players := world.players.get_all_players()
	for c: Creature in get_creature_nodes():
		c.update_interest(delta,players)
		c.server_step(delta)
	_director_t += delta
	if _director_t >= director_interval:
		_director_t = 0.0
		server_director_tick()


## One population pass: despawn far creatures, then spawn up to each def's quota where its spawn rule
## allows (time window, biome); herd animals (`params.group_min/max`) spawn as a family around a leader.
func server_director_tick() -> void:
	if not is_server():
		return
	var players := world.players.get_all_players()
	var positions: Array = []
	for p: Player in players:
		positions.append(p.global_position)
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
		if not in_time_window(def):
			continue
		var cap := alive_cap(def, positions.size())
		var batch := int(def.params.get("spawn_batch", 1))
		while batch > 0 and int(counts.get(def.id, 0)) < cap and total < max_creatures:
			batch -= 1
			var pos := _find_spawn_pos(def, positions)
			if pos == Vector3.INF:
				continue
			var size := CreatureAI.group_size(def.params, _rng.randf())
			size = mini(size, mini(cap - int(counts.get(def.id, 0)), max_creatures - total))
			var spawned := server_spawn_group(def, pos, size)
			counts[def.id] = int(counts.get(def.id, 0)) + spawned
			total += spawned


## Server: spawns `size` creatures, the first at `pos`, the rest scattered within `params.group_radius`
## and led by it (`Creature.leader_id`). Followers obey the def's spawn biomes and keep out of shelters and
## lamp light like the leader's spot does (a few tries each; a follower with no good spot is skipped).
## `settled`: the story gave this herd a home outside its usual biomes, so the home's biome counts too.
## Returns how many spawned.
func server_spawn_group(def: CreatureDef, pos: Vector3, size: int, settled := false) -> int:
	var family := def.id=="lantern_grazer" and size>1
	var anchor := Vector3(pos.x,world.get_height(pos.x,pos.z)+.45,pos.z)
	var leader := server_spawn(def.id, pos, 0, anchor if family else Vector3.INF, 0 if family else -1)
	if leader == 0:
		return 0
	var n := 1
	var slot := 1
	if family and world.story != null and not bool(world.story.wildlife().get("young", true)):
		slot = 2  # Slot 1 is the young one.
	for i in size - 1:
		var spot := _find_follower_pos(def, pos, settled)
		if spot == Vector3.INF:
			continue
		var id := server_spawn(def.id, spot, leader, anchor if family else Vector3.INF, slot if family else -1)
		if id == 0:
			continue
		n += 1
		slot += 1
	return n


func _find_follower_pos(def: CreatureDef, leader_pos: Vector3, settled: bool) -> Vector3:
	var radius := float(def.params.get("group_radius", 3.0))
	var here := biome_at(leader_pos) if settled else ""
	for attempt in follower_attempts:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(radius * 0.3, radius)
		var spot := leader_pos + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var biome := biome_at(spot)
		if ((settled and biome == here) or CreatureAI.biome_ok(biome, spawn_rule(def))) and not world.is_safe_from_creatures(spot):
			return spot
	return Vector3.INF


func _find_spawn_pos(def: CreatureDef, positions: Array) -> Vector3:
	var min_d := float(def.spawn.get("min_dist_from_players", 30.0))
	var max_d := float(def.params.get("spawn_max_dist", min_d + 20.0))
	var half := world.environment.get_world_size() * 0.5 - spawn_margin
	var pod := world.environment.get_poi("pod")
	var poi_name := str(def.params.get("poi", ""))
	for i in int(def.spawn.get("attempts", spawn_attempts)):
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
		if not CreatureAI.biome_ok(biome_at(pos), spawn_rule(def)):
			continue
		if def.id=="lantern_grazer" and not territory_free(pos):
			continue
		if CreatureAI.is_valid_spawn_pos(pos, positions, pod, min_d, despawn_distance * 0.9, pod_safe_radius,
				world.is_safe_from_creatures(pos), half):
			return pos
	return Vector3.INF

# A family keeps one ground mesh until its last member leaves, even if the leader dies.
var _nurseries: Dictionary = {}


func watch_nursery(c: Creature) -> void:
	var key := c.home
	if not _nurseries.has(key):
		var site := preload("res://game/creatures/nursery.gd").new()
		world.add_child(site)
		site.build(key,world)
		_nurseries[key] = {"node":site,"members":0}
	_nurseries[key].members += 1
	c.tree_exiting.connect(_leave_nursery.bind(key),CONNECT_ONE_SHOT)


func _leave_nursery(key: Vector3) -> void:
	_nurseries[key].members -= 1
	if _nurseries[key].members==0:
		if is_instance_valid(_nurseries[key].node):
			_nurseries[key].node.queue_free()
		_nurseries.erase(key)


func territory_free(at: Vector3) -> bool:
	for c in _live():
		if c.nest_slot>=0 and CreatureAI.flat_dist(at,c.home)<28.0:
			return false
	for offset in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var p: Vector3 = at+offset*1.5
		if absf(world.get_height(p.x,p.z)-at.y)>.47:
			return false
	return true


# One shared snapshot per half second, regardless of herd size.
var _machine_sources := PackedVector3Array()
var _noise_at := -1000


func nearest_hum(at: Vector3) -> Vector3:
	var now := Time.get_ticks_msec()
	if now-_noise_at>=500:
		_noise_at = now
		_machine_sources.clear()
		for m in world.power.get_machines():
			if m.powered and (m.demand_now>0 or m.output_now>0) and Machine.wants_hum(m.machine_def):
				_machine_sources.append(m.global_position)
	var best := Vector3.INF
	var closest := 9.*9.
	for pos in _machine_sources:
		var d := at.distance_squared_to(pos)
		if d<closest:
			closest = d
			best = pos
	return best
