class_name AftermathService
extends WorldService
## What the shared ending leaves behind in the same world. Lives as `world.story.aftermath` (child node
## "Aftermath" of StoryService, which forwards the hooks and saves it under `story.aftermath`).
##
## LIFT   - the Landing by the aft section: the crew's bench refines what players leave overnight, better on a
##          full larder; Sun's egg tray can be brought through. The planet's beat has stopped, grazers are few.
## GARDEN - the Overflow by the glowing pool: a parcel every morning, a wish on the hook to answer, two knocks
##          from below. Bold grazers in more places, and more hunters after them.
## RETURN - the second car runs: two stations players ride between, once per beat of the counterweight.
##
## The host owns everything; clients get the whole (small) state in one RPC. Saves with an ending chosen
## before this existed have no "aftermath" and simply start it when they load.

signal aftermath_changed

const POLL_S := 0.5
## Seconds until the next search when there was no room for a site.
const RETRY_S := 20.0
const STATIONS: Array[String] = ["ring", "cave"]
## Site id -> [point of interest, footprint radius (m), search salt, map label].
const SITES: Dictionary = {
	"landing": ["aft_section", 5.4, 11, "The landing"],
	"overflow": ["glow_pool", 3.0, 12, "Overflow pipe"],
	"ring": ["ruin_ring", 4.4, 13, "Car: stone ring"],
	"cave": ["cave", 4.4, 14, "Car: crystal cave"],
}
const ROUTE_SITES: Dictionary = {
	StoryService.LIFT: ["landing"], StoryService.GARDEN: ["overflow"], StoryService.RETURN: ["ring", "cave"],
}
## Catching up after a long absence is capped.
const MAX_DAWNS := 3
const MSG_FULL := "The bin is full until morning"
const MSG_TANK := "The counterweight is still filling"
const MSG_PARKED := "Something is standing on the other platform"

var config: AftermathConfig = AftermathConfig.load_default()
## Site id -> Transform3D.
var sites: Dictionary[String, Transform3D] = {}
var intake: Dictionary = {}
var outbox: Dictionary = {}
var bowls := 0
var egg_days := 0
var egg_watered := false
var hatched := false
var wish := 0
## What was sent down is on its way: the next parcel answers it.
var wish_sent := false
var parcels_given := 0
var parcels_waiting := 0
var car_at := "ring"
var last_trip := -1.0
var last_dawn := -1

var _view: AftermathView
var _poll := 0.0
var _ride_left := -1.0


func on_world_configured() -> void:
	if _view != null:
		return
	_view = AftermathView.new()
	_view.name = "Aftermath"
	world.add_child(_view)
	_view.setup(self)
	_show()


func on_peer_ready(info: PlayerInfo) -> void:
	if info.peer_id != multiplayer.get_unique_id():
		_rpc_state.rpc_id(info.peer_id, serialize())


func serialize() -> Dictionary:
	var at := {}
	for id: String in sites:
		at[id] = StorySites.pack(sites[id])
	return {"sites": at, "intake": intake.duplicate(), "outbox": outbox.duplicate(), "bowls": bowls, "egg_days": egg_days,
		"egg_watered": egg_watered, "hatched": hatched, "wish": wish, "wish_sent": wish_sent, "given": parcels_given,
		"waiting": parcels_waiting, "car": car_at, "trip": last_trip, "dawn": last_dawn}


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
	intake = _items(data.get("intake"))
	outbox = _items(data.get("outbox"))
	bowls = clampi(int(data.get("bowls", 0)), 0, config.bowls)
	egg_days = clampi(int(data.get("egg_days", 0)), 0, config.egg_days)
	egg_watered = bool(data.get("egg_watered", false))
	hatched = bool(data.get("hatched", false))
	wish = maxi(0, int(data.get("wish", 0)))
	wish_sent = bool(data.get("wish_sent", false))
	parcels_given = maxi(0, int(data.get("given", 0)))
	parcels_waiting = clampi(int(data.get("waiting", 0)), 0, config.parcels_waiting)
	car_at = "cave" if str(data.get("car", "ring")) == "cave" else "ring"
	last_trip = float(data.get("trip", -1.0))
	last_dawn = int(data.get("dawn", -1))


static func _items(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for id: Variant in v:
			if Content.has_item(str(id)) and int(v[id]) > 0:
				out[str(id)] = int(v[id])
	return out


# --- Queries ------------------------------------------------------------------------------------------------

func route() -> String:
	return world.story.route if world != null and world.story != null else ""


## True once the pumps stand still: no more beat anywhere.
func heart_silent() -> bool:
	return sites.has("landing")


## How the ending changed the animals (merged into StoryService.wildlife()).
func wildlife() -> Dictionary:
	if sites.has("landing") and not hatched:
		return {"grazer_share": config.flooded_grazers, "young": false}
	if sites.has("overflow"):
		return {"grazers": config.kept_grazers, "grove": true, "flee": config.kept_flee, "stalkers": config.kept_stalkers}
	if sites.has("ring"):
		return {"grazers": config.crossing_grazers, "grove": true}
	return {}


## [label, position] of every site, for the map.
func get_markers() -> Array[Array]:
	var out: Array[Array] = []
	for id: String in sites:
		var label := str(SITES[id][3])
		if (id == "landing" and not outbox.is_empty()) or (id == "overflow" and parcels_waiting > 0):
			label += " (ready)"
		out.append([label, sites[id].origin])
	return out


func current_wish() -> Array:
	return config.wishes[wish % config.wishes.size()] if not config.wishes.is_empty() else []


## Bowls of food an item makes (0 or 1).
func is_meal(item_id: String) -> bool:
	var def := Content.get_item(item_id) if item_id != "" else null
	return def != null and float(def.consume_effects.get("hunger", 0.0)) >= config.bowl_min_hunger


func intake_count() -> int:
	var n := 0
	for id: String in intake:
		n += int(intake[id])
	return n


## Share of the counterweight tank that is full (1 = the car can go).
func tank_fill() -> float:
	if last_trip < 0.0 or world.environment == null:
		return 1.0
	var gone := world.environment.get_world_clock() - last_trip
	return 1.0 if gone < 0.0 else clampf(gone / maxf(1.0, config.refill_s), 0.0, 1.0)


## Dawns since the world began.
func dawn_index() -> int:
	var t := world.time_service
	return floori(float(t.day) + t.time_of_day - t.config.night_end) if t != null else 0


## What the next collected parcel holds.
func parcel_contents(index: int) -> Dictionary:
	if index == 0 or config.parcels.is_empty():
		return config.first_parcel
	return config.parcels[(index - 1) % config.parcels.size()]


# --- Host rules -----------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if world == null or not world.is_configured() or not is_server():
		return
	if _ride_left >= 0.0:
		_ride_left -= delta
		if _ride_left < 0.0:
			_arrive()
	_poll += delta
	if _poll < POLL_S:
		return
	_poll = 0.0
	server_poll()
	if route() != "" and sites.is_empty():
		_poll = POLL_S - RETRY_S


## Host: starts the aftermath once an ending is chosen, then one step per dawn.
func server_poll() -> void:
	if route() == "":
		return
	if sites.is_empty():
		_begin()
		return
	var today := dawn_index()
	if last_dawn > today:
		last_dawn = today
	if last_dawn == today:
		return
	var steps := mini(today - last_dawn, MAX_DAWNS)
	last_dawn = today
	for i in steps:
		_dawn()
	_publish()


func _begin() -> void:
	var avoid := world.story.story_circles()
	for id: String in ROUTE_SITES[route()]:
		var spec: Array = SITES[id]
		var near := world.environment.get_poi(str(spec[0]))
		var ring := config.landing_ring if id == "landing" else (config.overflow_ring if id == "overflow" else config.station_ring)
		var at := StorySites.find(world, near, ring, float(spec[1]), int(spec[2]), avoid)
		if not at.is_finite():
			# A whole ring built over: look further out before giving up until the next poll.
			at = StorySites.find(world, near, Vector2(ring.y, ring.y * 2.0), float(spec[1]), int(spec[2]), avoid)
		if not at.is_finite():
			sites.clear()
			return
		sites[id] = StorySites.facing(at, near)
		avoid.append(Vector3(at.x, at.z, float(spec[1])))
	last_dawn = dawn_index()
	parcels_waiting = 1 if sites.has("overflow") or sites.has("ring") else 0
	_publish()


func _dawn() -> void:
	if sites.has("landing"):
		_work_night()
		if egg_watered and not hatched:
			egg_watered = false
			egg_days += 1
			if egg_days >= config.egg_days:
				hatched = true
				_welcome_family()
	elif sites.has("overflow"):
		if wish_sent:
			wish_sent = false
			for item: String in current_wish()[2]:
				outbox[item] = int(outbox.get(item, 0)) + int(current_wish()[2][item])
			wish += 1
		parcels_waiting = mini(parcels_waiting + 1, config.parcels_waiting)


## The bench: everything in the bin becomes its finished form. With bowls on the shelf more gets done.
func _work_night() -> void:
	if intake.is_empty():
		return
	var rate := 1.0
	if bowls >= config.bowls_per_night:
		bowls -= config.bowls_per_night
		rate = config.fed_bonus
	for raw: String in intake:
		var job: Array = config.workshop.get(raw, [])
		if job.size() == 2:
			outbox[job[0]] = int(outbox.get(job[0], 0)) + ceili(float(intake[raw]) * float(job[1]) * rate)
	intake.clear()


## The hatchlings' first family grazes near the tray, if anyone is around to see it.
func _welcome_family() -> void:
	var def := Content.get_creature("lantern_grazer")
	var at := sites["landing"] * Vector3(0, 0, 14)
	if def == null or world.creatures == null:
		return
	for p: Player in world.players.get_all_players():
		if p.global_position.distance_to(at) < world.creatures.despawn_distance * 0.8:
			world.creatures.server_spawn_group(def, at, int(def.params.get("group_max", 4)))
			return


# --- Requests --------------------------------------------------------------------------------------------------

func request_use(id: String, item_id: String = "") -> void:
	_srv_use.rpc_id(1, id, item_id)


@rpc("any_peer", "call_local", "reliable")
func _srv_use(id: String, item_id: String) -> void:
	if not is_server() or not AftermathView.TARGETS.has(id):
		return
	var key := sender_key()
	var site := str(AftermathView.TARGETS[id][0])
	if key == "" or not sites.has(site) or world.survival.is_dead(key):
		return
	var player := world.players.get_player_by_key(key)
	var at := AftermathView.target_position(self, id)
	if player == null or player.global_position.distance_to(at) > config.reach:
		return
	var inv := world.inventory.get_player_inventory(key)
	if inv == null:
		return
	match id:
		"bin":
			_fill_bin(key, inv, item_id, at)
		"finished":
			_hand_out(key, outbox, at)
			outbox.clear()
		"larder":
			if bowls >= config.bowls or not is_meal(item_id) or not _take(key, item_id, 1):
				return
			bowls += 1
			_rpc_sound.rpc("item_pickup", at)
		"tray":
			if hatched or egg_watered or not config.egg_water.has(item_id) or not _take(key, item_id, 1):
				return
			egg_watered = true
			_rpc_sound.rpc("drink_water", at)
		"door", "pipe":
			_rpc_knock.rpc(id)
			return
		"basket", "car_basket":
			_open_basket(key, at)
		"hook":
			var want := current_wish()
			if wish_sent or want.is_empty() or not _take(key, str(want[0]), int(want[1])):
				return
			wish_sent = true
			_rpc_sound.rpc("door", at)
		_:
			_pull_lever(key, id)
			return
	_publish()


func _take(key: String, item_id: String, count: int) -> bool:
	return world.inventory.server_take(InventoryService.player_inv_id(key), {item_id: count})


func _fill_bin(key: String, inv: Inventory, item_id: String, at: Vector3) -> void:
	if not config.workshop.has(item_id):
		return
	var n := mini(inv.count_of(item_id), config.intake_cap - intake_count())
	if n <= 0:
		_tell(key, MSG_FULL)
		return
	if _take(key, item_id, n):
		intake[item_id] = int(intake.get(item_id, 0)) + n
		_rpc_sound.rpc("gather_metal", at)


func _hand_out(key: String, items: Dictionary, at: Vector3) -> void:
	if items.is_empty():
		return
	for item: String in items:
		world.inventory.server_give(key, item, int(items[item]))
	_rpc_sound.rpc("item_pickup", at)


func _open_basket(key: String, at: Vector3) -> void:
	var all := outbox.duplicate()
	if sites.has("ring"):
		if parcels_waiting > 0:
			all = config.car_parcel.duplicate()
	else:
		for i in parcels_waiting:
			var part := parcel_contents(parcels_given + i)
			for item: String in part:
				all[item] = int(all.get(item, 0)) + int(part[item])
	parcels_given += parcels_waiting
	parcels_waiting = 0
	outbox.clear()
	_hand_out(key, all, at)


# --- The second car ----------------------------------------------------------------------------------------------

## The lever in the car sends it off; the one on a tank calls it over.
func _pull_lever(key: String, id: String) -> void:
	var there := str(AftermathView.TARGETS[id][0])
	var call := id.begins_with("call")
	if _ride_left >= 0.0 or (call == (car_at == there)):
		return
	if tank_fill() < 1.0:
		_tell(key, MSG_TANK)
		return
	if _is_parked("cave" if car_at == "ring" else "ring"):
		_tell(key, MSG_PARKED)
		return
	_ride_left = config.ride_fade_s
	_rpc_depart.rpc(car_at)


## A vehicle or another loose body where the car would come up.
func _is_parked(station: String) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.8, 2.6, 3.8)
	q.shape = box
	q.transform = sites[station] * Transform3D(Basis.IDENTITY, Vector3(0, 1.9, 0))
	for hit: Dictionary in world.get_world_3d().direct_space_state.intersect_shape(q, 16):
		var body: Variant = hit.get("collider")
		if body is RigidBody3D or (body is CharacterBody3D and not body is Player and not body is Creature):
			return true
	return false


func _arrive() -> void:
	if not sites.has("ring") or not sites.has("cave"):
		return
	var from := car_at
	car_at = "cave" if from == "ring" else "ring"
	last_trip = world.environment.get_world_clock()
	var riders: Array[Array] = []
	for p: Player in world.players.get_all_players():
		if world.survival.is_dead(p.player_key):
			continue
		var local := sites[from].affine_inverse() * p.global_position
		if AftermathView.in_car(local):
			riders.append([p.player_key, sites[car_at] * (local + Vector3.UP * 0.05)])
			continue
		local = sites[car_at].affine_inverse() * p.global_position
		if AftermathView.in_car(local, 0.5):
			riders.append([p.player_key, sites[car_at] * Vector3(0, 0.6, 2.4)])
	# The state first: the car stands there before anyone is moved into it.
	_publish()
	for r: Array in riders:
		world.players.server_teleport(r[0], r[1])


# --- Replication ------------------------------------------------------------------------------------------------

func _publish() -> void:
	_rpc_state.rpc(serialize())


@rpc("authority", "call_local", "reliable")
func _rpc_state(data: Dictionary) -> void:
	if not is_server():
		_read(data)
	_show()


func _show() -> void:
	if world != null and world.environment != null:
		world.environment.heart_silent = heart_silent()
	if _view != null:
		_view.refresh()
	aftermath_changed.emit()
	if world != null and world.story != null:
		world.story.refresh_wildlife()


@rpc("authority", "call_local", "unreliable")
func _rpc_sound(id: String, at: Vector3) -> void:
	Sfx.play_3d(_view, id, at)


@rpc("authority", "call_local", "reliable")
func _rpc_knock(id: String) -> void:
	if _view != null:
		_view.knock(id)


@rpc("authority", "call_local", "reliable")
func _rpc_depart(station: String) -> void:
	if _view != null and sites.has(station):
		_view.depart(station)


func _tell(key: String, text: String) -> void:
	var peer := peer_for_key(key)
	if peer == multiplayer.get_unique_id():
		world.request_ui("message", {"text": text})
	elif peer > 0:
		_cl_message.rpc_id(peer, text)


@rpc("authority", "call_remote", "reliable")
func _cl_message(text: String) -> void:
	world.request_ui("message", {"text": text})
