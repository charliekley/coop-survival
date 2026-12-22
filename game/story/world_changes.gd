class_name WorldChanges
extends WorldService
## How the world answers to what the players found or did, slowly and for good. Lives as
## `world.story.changes` (child node "Changes" of StoryService, which forwards the hooks and saves it under
## `story.changes`).
##
## POOL  - surveying the glowing pool: that night a school of lights swims in it; from the next dawn a trail
##         leads up the bank to a family of grazers that lives there.
## RING  - surveying the stone ring: the cups round it fill and the counterstones move with the beat; from the next
##         dawn the platform holds air.
## HERDS - animals killed by people are remembered: past a threshold every herd carries its lure dark and
##         runs early, until enough quiet days have passed.
##
## A flooded nursery (AftermathService, LIFT) ends the first two again. The host owns the state; clients get
## it whole. Saves from before this start with what the crew had already surveyed.

signal changed

enum Stage { ASLEEP, STIRRING, AWAKE }

const POLL_S := 1.0
const POOL_LOG := "survey_glow_pool"
const RING_LOG := "survey_ruin_ring"
const UNKNOWN := -1000000
const NEST_SALT := 21
const NEST_RADIUS := 2.6
const GRAZER := "lantern_grazer"

var config: ChangesConfig = ChangesConfig.load_default()
## Dawn index each site was surveyed in (UNKNOWN = not yet).
var pool_since := UNKNOWN
var ring_since := UNKNOWN
var pool := Stage.ASLEEP
var ring := Stage.ASLEEP
## The family's nest (INF until there is one).
var nest := Vector3.INF
## Which balance posts had room when the world got them (bit per post, -1 = not placed yet).
var posts := -1
var hunted := 0.0
var wary := false
var last_dawn := UNKNOWN
## The family was killed: nobody comes back before this dawn.
var empty_until := UNKNOWN

var _view: ChangesView
var _poll := 0.0
## Dawn of the last search for a nest: one try a day when the shore is built over.
var _nest_tried := UNKNOWN


func on_world_configured() -> void:
	if _view != null:
		return
	_view = ChangesView.new()
	_view.name = "WorldChanges"
	world.add_child(_view)
	_view.setup(self)
	world.register_air_provider(is_ring_air)
	if is_server() and world.creatures != null:
		world.creatures.creature_died.connect(_on_creature_died)
	_show()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		_rpc_state.rpc_id(info.peer_id, serialize())


func serialize() -> Dictionary:
	return {"pool_since": pool_since, "ring_since": ring_since, "pool": pool, "ring": ring, "posts": posts,
		"nest": Codec.v3(nest) if nest.is_finite() else [], "hunted": hunted, "wary": wary, "dawn": last_dawn, "empty": empty_until}


func deserialize(data: Dictionary) -> void:
	_read(data)
	_show()


func _read(data: Dictionary) -> void:
	pool_since = int(data.get("pool_since", UNKNOWN))
	ring_since = int(data.get("ring_since", UNKNOWN))
	pool = clampi(int(data.get("pool", 0)), Stage.ASLEEP, Stage.AWAKE) as Stage
	ring = clampi(int(data.get("ring", 0)), Stage.ASLEEP, Stage.AWAKE) as Stage
	posts = clampi(int(data.get("posts", -1)), -1, (1 << config.posts) - 1)
	nest = Codec.to_v3(data.get("nest"), Vector3.INF)
	hunted = clampf(float(data.get("hunted", 0.0)), 0.0, config.memory_max)
	wary = bool(data.get("wary", false))
	last_dawn = int(data.get("dawn", UNKNOWN))
	empty_until = int(data.get("empty", UNKNOWN))


# --- Queries ------------------------------------------------------------------------------------------------

func wildlife() -> Dictionary:
	return {"flee": config.wary_flee, "dark": true} if wary else {}


## Air provider: the platform of the woken ring.
func is_ring_air(pos: Vector3) -> bool:
	if ring != Stage.AWAKE:
		return false
	var c := world.environment.get_poi("ruin_ring")
	return Vector2(pos.x - c.x, pos.z - c.z).length() <= config.air_radius and pos.y > c.y - 2.0 and pos.y < c.y + config.air_height


func post_position(i: int) -> Vector3:
	var c := world.environment.get_poi("ruin_ring")
	var a := TAU * (float(i) + 0.5) / config.posts
	var at := c + Vector3(cos(a), 0, sin(a)) * config.post_radius
	at.y = world.get_height(at.x, at.z)
	return at


## Ground this took: the balance posts and the family's nest (x, z, radius).
func circles() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if nest.is_finite():
		out.append(Vector3(nest.x, nest.z, NEST_RADIUS))
	if posts > 0:
		for i in config.posts:
			if posts & (1 << i):
				var p := post_position(i)
				out.append(Vector3(p.x, p.z, 1.1))
	return out


# --- Host rules -----------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured() or not is_server():
		return
	_poll += delta
	if _poll < POLL_S:
		return
	_poll = 0.0
	server_poll()


func server_poll() -> void:
	var story := world.story
	var before := serialize()
	var today := story.aftermath.dawn_index()
	if last_dawn == UNKNOWN or last_dawn > today:
		last_dawn = today
	while last_dawn < today and hunted > 0.0:
		last_dawn += 1
		hunted = hunted * config.fade if hunted > 0.5 else 0.0
	last_dawn = today
	_update_wary()
	if pool_since == UNKNOWN and story.crew_found(POOL_LOG):
		pool_since = today
	if ring_since == UNKNOWN and story.crew_found(RING_LOG):
		ring_since = today
	if posts < 0:
		_place_posts()
	var flooded := story.aftermath.heart_silent()
	pool = _stage(pool_since, today, flooded)
	ring = _stage(ring_since, today, flooded)
	if pool == Stage.AWAKE and not nest.is_finite() and _nest_tried != today:
		_nest_tried = today
		nest = StorySites.settle(world, world.environment.get_poi("glow_pool"), config.nest_ring, NEST_RADIUS, NEST_SALT, story.story_circles())
	if serialize() != before:
		_publish()
	if pool == Stage.AWAKE and nest.is_finite():
		_keep_family(today)


static func _stage(since: int, today: int, flooded: bool) -> Stage:
	if since == UNKNOWN or flooded:
		return Stage.ASLEEP
	return Stage.AWAKE if today > since else Stage.STIRRING


## Balance posts stand only where nobody has built.
func _place_posts() -> void:
	posts = 0
	for i in config.posts:
		var at := post_position(i)
		var free := true
		for id: int in world.building.get_pieces():
			var p := world.building.get_piece_transform(id).origin
			free = free and Vector2(p.x - at.x, p.z - at.z).length() > StorySites.PIECE_GAP
		if free:
			posts |= 1 << i


func _update_wary() -> void:
	# A little slack on the way down, so one more kill does not flip it back and forth.
	if hunted >= config.wary_at:
		wary = true
	elif hunted < config.wary_at * 0.5:
		wary = false


## One herd lives by the pool. It leaves with the last player nearby and is back when someone returns.
func _keep_family(today: int) -> void:
	var service := world.creatures
	if service == null or not service.ai_enabled or today < empty_until:
		return
	var near := INF
	for p: Player in world.players.get_all_players():
		near = minf(near, CreatureAI.flat_dist(p.global_position, nest))
	if near > config.nest_wake or near < config.nest_hide or not service.territory_free(nest):
		return
	var def := Content.get_creature(GRAZER)
	if def == null or service.get_creature_nodes().size() + config.nest_size > service.max_creatures:
		return
	service.server_spawn_group(def, nest, config.nest_size, true)


func _on_creature_died(entity_id: int, creature_id: String) -> void:
	var c := world.creatures.get_creature(entity_id)
	if c == null or not config.herd.has(creature_id) or c.last_attacker == "":
		return
	hunted = minf(hunted + 1.0, config.memory_max)
	if nest.is_finite() and c.nest_slot >= 0 and CreatureAI.flat_dist(c.home, nest) < NEST_RADIUS:
		var left := 0
		for n: Node3D in world.creatures.get_creature_nodes():
			var other := n as Creature
			if other != c and other.is_alive() and other.nest_slot >= 0 and CreatureAI.flat_dist(other.home, nest) < NEST_RADIUS:
				left += 1
		if left == 0:
			empty_until = world.story.aftermath.dawn_index() + 2
	_update_wary()
	_publish()


# --- Replication ------------------------------------------------------------------------------------------------

func _publish() -> void:
	_rpc_state.rpc(serialize())


@rpc("authority", "call_local", "reliable")
func _rpc_state(data: Dictionary) -> void:
	if not is_server():
		_read(data)
	_show()


func _show() -> void:
	if _view != null:
		_view.refresh()
	changed.emit()
	if world != null and world.story != null:
		world.story.refresh_wildlife()
