class_name SideStories
extends WorldService
## Two optional stories told by things lying about, never announced and never needed. Lives as
## `world.story.traces` (child node "Traces" of StoryService, saved as `story.traces`).
##
## THE FIRST PASSENGER - the lost pod's door and seat lie outside it; cairns with a turn of blue thread and two
##   kinds of footprints lead to a stone hide. Its door has two dents and opens to exactly that many knocks.
##   Inside, everybody finds one keepsake.
## THE TRENCHES - Reyes dug up both rails at the ore field and followed the cold one with flags. His case is
##   held by the rail's own clamps, which let go for a moment when the beat passes.
##
## CLUES - what notes used to explain: the warm split the grazers sleep at in the grove, and the line of lit
##   studs that leaves the monolith for the broken stern once its message has been read.
##
## The host finds the spots once, after the world exists (old worlds included), and saves them.

signal changed

const POLL_S := 1.0
const HIDE_RADIUS := 3.3
const TRENCH_RADIUS := 3.3
const CASE_RADIUS := 1.5
const BED_RADIUS := 2.5
const SALT_BED := 35
const CARRIER_LOG := "survey_monolith"
const SALT_HIDE := 31
const SALT_HOT := 32
const SALT_COLD := 33
const SALT_CASE := 34
const SITES: Dictionary = {"hide": HIDE_RADIUS, "hot": TRENCH_RADIUS, "cold": TRENCH_RADIUS, "case": CASE_RADIUS,
	"bed": BED_RADIUS}
## Clients see the clamps let go a little before the host does: this much is forgiven (s).
const LATE_S := 0.5
const REVEAL_STEP := 12.0
const ROUND_MAX := 12

var config: SideConfig = SideConfig.load_default()
## Site id (SITES) -> Transform3D.
var sites: Dictionary[String, Transform3D] = {}
var hide_open := false
var case_open := false
## The monolith has been read: the way it points is lit.
var carrier := false
## Player keys that took their keepsake.
var taken: Array[String] = []

var _view: SideStoriesView
var _poll := 0.0
var _retry_msec := 0
## Next site to look for.
var _turn := 0
var _knocks := 0
var _knock_left := 0.0


func on_world_configured() -> void:
	if _view != null:
		return
	_view = SideStoriesView.new()
	_view.name = "Traces"
	world.add_child(_view)
	_view.setup(self)
	_show()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		_rpc_state.rpc_id(info.peer_id, serialize())
	if case_open:
		_reveal(info.player_key)


func serialize() -> Dictionary:
	var at := {}
	for id: String in sites:
		at[id] = StorySites.pack(sites[id])
	return {"sites": at, "hide": hide_open, "case": case_open, "carrier": carrier, "taken": taken.duplicate()}


func deserialize(data: Dictionary) -> void:
	_read(data)
	_show()


func _read(data: Dictionary) -> void:
	sites.clear()
	var at: Variant = data.get("sites", {})
	if at is Dictionary:
		for id: Variant in at:
			var t: Variant = StorySites.unpack(at[id])
			if SITES.has(str(id)) and t != null:
				sites[str(id)] = t
	hide_open = bool(data.get("hide", false))
	case_open = bool(data.get("case", false))
	carrier = bool(data.get("carrier", false))
	taken.clear()
	var who: Variant = data.get("taken", [])
	if who is Array:
		for key: Variant in who:
			taken.append(str(key))


## Ground these stories use, as circles (x, z, radius).
func circles() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for id: String in sites:
		out.append(Vector3(sites[id].origin.x, sites[id].origin.z, SITES[id]))
	return out


## Seconds since a beat passed the case (INF when there are no beats any more).
func since_beat() -> float:
	var env := world.environment
	if env == null or env.heartbeat_config == null or env.heart_silent or not sites.has("case"):
		return INF
	var o := env.get_heartbeat_origin()
	var at := sites["case"].origin
	var cfg := env.heartbeat_config
	var d := Vector2(at.x - o.x, at.z - o.z).length()
	return fposmod(env.get_world_clock() - d / maxf(cfg.wave_speed, 0.01), cfg.period_s)


## The clamps hang open during a beat, and for good once nothing drives them.
func clamps_open() -> bool:
	var t := since_beat()
	return case_open or t == INF or t < config.clamp_open_s


# --- Host rules -----------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured() or not is_server():
		return
	if _knock_left > 0.0:
		_knock_left -= delta
		if _knock_left <= 0.0:
			_end_round()
	if sites.size() == SITES.size() and carrier:
		return
	_poll += delta
	if _poll < POLL_S:
		return
	_poll = 0.0
	server_poll()


## Host, once a second until there is nothing left to wait for.
func server_poll() -> void:
	if not carrier and world.story.crew_found(CARRIER_LOG):
		carrier = true
		_publish()
	if sites.size() == SITES.size() or Time.get_ticks_msec() < _retry_msec:
		return
	# One search a second: each may look at a few thousand spots.
	var ids := SITES.keys()
	while _turn < ids.size() and sites.has(str(ids[_turn])):
		_turn += 1
	if _turn < ids.size():
		_place(str(ids[_turn]))
		_turn += 1
	if _turn >= ids.size():
		_turn = 0
		_publish()
		if sites.size() < SITES.size():
			# Built over: look again now and then, not every second.
			_retry_msec = Time.get_ticks_msec() + int(AftermathService.RETRY_S * 1000.0)


## Finds every spot that is still missing, at once.
func server_place() -> void:
	for id: String in SITES:
		if not sites.has(id):
			_place(id)
	_publish()


func _place(id: String) -> void:
	var env := world.environment
	var ore := env.get_poi("ore_field")
	match id:
		"hide":
			_put(id, env.get_poi("lost_pod"), config.hide_ring, SALT_HIDE, env.get_poi("lost_pod"))
		"hot":
			_put(id, ore, config.trench_ring, SALT_HOT, env.get_poi("ruin_ring"))
		"cold":
			_put(id, ore, config.trench_ring, SALT_COLD, env.get_poi("cave"))
		"case":
			if not sites.has("cold"):
				return
			var from := sites["cold"].origin
			var to := env.get_poi("cave")
			var dir := Vector3(to.x - from.x, 0, to.z - from.z)
			# Short of the cave mouth when the ore field lies close to it.
			var along := from + dir.normalized() * minf(config.case_distance, dir.length() * 0.6)
			_put(id, along, Vector2(0.0, config.case_shift), SALT_CASE, from)
		"bed":
			_put(id, env.get_poi("grove"), config.bed_ring, SALT_BED, env.get_poi("grove"))


func _put(id: String, near: Vector3, ring: Vector2, salt: int, look: Vector3) -> void:
	var at := StorySites.settle(world, near, ring, SITES[id], salt, world.story.story_circles())
	if at.is_finite():
		sites[id] = StorySites.facing(at, look)


# --- Requests --------------------------------------------------------------------------------------------------

func request_use(id: String) -> void:
	_srv_use.rpc_id(1, id)


@rpc("any_peer", "call_local", "reliable")
func _srv_use(id: String) -> void:
	if not is_server() or not SideStoriesView.TARGETS.has(id):
		return
	var key := sender_key()
	if key == "" or not sites.has(str(SideStoriesView.TARGETS[id][0])) or world.survival.is_dead(key):
		return
	var player := world.players.get_player_by_key(key)
	var at := SideStoriesView.target_position(self, id)
	if player == null or player.global_position.distance_to(at) > config.reach:
		return
	match id:
		"door":
			if hide_open:
				return
			_knocks = mini(_knocks + 1, ROUND_MAX)
			_knock_left = config.knock_pause_s
			_rpc_sound.rpc("gather_rock", at)
		"keepsake":
			if not hide_open or taken.has(key):
				return
			taken.append(key)
			world.inventory.server_give(key, config.keepsake, 1)
			_rpc_sound.rpc("item_pickup", at)
			_publish()
		"case":
			var t := since_beat()
			if case_open or (t != INF and t > config.clamp_open_s + LATE_S):
				return
			case_open = true
			for item: String in config.case_contents:
				world.inventory.server_give(key, item, int(config.case_contents[item]))
			_rpc_sound.rpc("door", at)
			for p: Player in world.players.get_all_players():
				_reveal(p.player_key)
			_publish()


## The knocking stopped: only the right number moves the slab.
func _end_round() -> void:
	var right := _knocks == config.hide_knocks
	_knocks = 0
	if not right or hide_open or not sites.has("hide"):
		return
	hide_open = true
	_rpc_sound.rpc("door", SideStoriesView.target_position(self, "door"))
	_publish()


## Reyes's chart: the ground along both rails, for everyone's map.
func _reveal(key: String) -> void:
	var env := world.environment
	var points: Array[Vector3] = [env.get_poi("ruin_ring"), sites["hot"].origin if sites.has("hot") else env.get_poi("ore_field"),
		sites["cold"].origin if sites.has("cold") else env.get_poi("ore_field"), env.get_poi("cave")]
	for i in points.size() - 1:
		var length := points[i].distance_to(points[i + 1])
		var steps := maxi(1, ceili(length / REVEAL_STEP))
		for s in steps + 1:
			world.story.server_chart(key, points[i].lerp(points[i + 1], float(s) / steps))


# --- Replication ------------------------------------------------------------------------------------------------

func _publish() -> void:
	_rpc_state.rpc(serialize())


@rpc("authority", "call_local", "reliable")
func _rpc_state(data: Dictionary) -> void:
	if not is_server():
		_read(data)
	_show()


@rpc("authority", "call_local", "reliable")
func _rpc_sound(id: String, at: Vector3) -> void:
	Sfx.play_3d(_view, id, at)


func _show() -> void:
	if _view != null:
		_view.refresh()
	changed.emit()
