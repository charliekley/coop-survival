class_name CollectorMachine
extends FarmMachine
## Water collector (Grounded-style, no power): a dish and tank that fill slowly on their own, faster
## at night and in humid biomes. Walk up to drink (thirst) or, when not thirsty, bottle a pouch.
## MachineDef.params: capacity (units), rate_mult, bottle_item, bottle_cost (units), drink_mult,
## filtered (bool, shows the filter cartridge).

## Replicated: tank fill 0..100 (whole percent) so the basin shows the level on every peer.
var water_pct: int = 0

## Server: water units in the tank (water_pct is derived from it).
var water: float = 0.0
## Tests: force a biome id instead of looking it up from the position.
var biome_override: String = ""

var _water_mesh: MeshInstance3D
var _shown_pct: int = -1


func _sync_props() -> PackedStringArray:
	return SYNC_PROPS + PackedStringArray(["water_pct"])


func capacity() -> float:
	return maxf(1.0, float(_param("capacity", 100.0)))


func biome_id() -> String:
	if biome_override != "":
		return biome_override
	return world.environment.get_biome_id(global_position.x, global_position.z)


## Water units per second right now (biome, time of day, machine upgrade).
func current_rate() -> float:
	var cfg := get_config()
	var rate := cfg.collector_base_rate * float(_param("rate_mult", 1.0))
	rate *= float(cfg.collector_biome_mult.get(biome_id(), 1.0))
	if world.time_service != null and world.time_service.is_night():
		rate *= cfg.collector_night_mult
	if world.time_service != null:
		rate *= world.time_service.weather.collector_at(global_position)
	return rate


func serialize_entity() -> Dictionary:
	var d := super.serialize_entity()
	d["water"] = water
	return d


func deserialize_entity(data: Dictionary) -> void:
	super.deserialize_entity(data)
	water = clampf(float(data.get("water", 0.0)), 0.0, capacity())
	_update_pct()


func machine_tick(delta: float) -> void:
	if water < capacity():
		water = minf(capacity(), water + current_rate() * delta)
	_update_pct()
	set_status("Water %d%%%s" % [water_pct, " (full)" if water >= capacity() else ""])


func _update_pct() -> void:
	water_pct = clampi(roundi(water / capacity() * PERCENT), 0, 100)


# --- Interaction ----------------------------------------------------------------------------------

func _local_thirst() -> float:
	var s := world.survival.get_local_stats() if world != null and world.survival != null else {}
	return float(s.get("thirst", 0.0))


func wants_drink() -> bool:
	return _local_thirst() < get_config().drink_below_thirst


func get_interact_prompt(_player: Player) -> String:
	var name_ := machine_def.display_name if machine_def != null else "Collector"
	if water_pct <= 0:
		return "%s (empty)" % name_
	var item := Content.item_name(str(_param("bottle_item", "water_pouch")))
	return "Drink from %s (%d%%)" % [name_, water_pct] if wants_drink() else "Bottle %s (%d%%)" % [item, water_pct]


func _on_interacted(_player: Player) -> void:
	if world == null:
		return
	request_collect(wants_drink())


func request_collect(drink: bool) -> void:
	_srv_collect.rpc_id(1, drink)


@rpc("any_peer", "call_local", "reliable")
func _srv_collect(drink: bool) -> void:
	if not is_server():
		return
	server_collect(_caller_key(), drink)


## Server: drink (thirst) or fill one bottle for `key`. Returns whether anything happened.
func server_collect(key: String, drink: bool) -> bool:
	if key == "" or not _in_reach(key):
		return false
	var cfg := get_config()
	if drink:
		var units := minf(cfg.drink_units, water)
		if units <= 0.0 or world.survival.is_dead(key):
			return false
		water -= units
		_update_pct()
		world.survival.server_apply_effects(key, {"thirst": units * cfg.thirst_per_unit * float(_param("drink_mult", 1.0))})
		return true
	var cost := float(_param("bottle_cost", 40.0))
	var item := str(_param("bottle_item", "water_pouch"))
	if water < cost or not Content.has_item(item):
		return false
	if world.inventory.server_give(key, item, 1, false) > 0:
		return false
	water -= cost
	_update_pct()
	return true


# --- Visuals ----------------------------------------------------------------------------------------

func _build_visuals() -> void:
	var metal := material(Color(0.55, 0.58, 0.6), 0.5, 0.7)
	var dark := material(Color(0.2, 0.22, 0.25), 0.7, 0.4)
	var glass := material(Color(0.7, 0.9, 1.0), 0.1, 0.0, 0.0, 0.28)
	var filtered := bool(_param("filtered", false))
	part(_visual_root, cyl(0.55, 0.6, 0.12), dark, Vector3(0, 0.06, 0))
	part(_visual_root, cyl(0.4, 0.4, 1.0, 20), glass, Vector3(0, 0.62, 0))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			part(_visual_root, cyl(0.03, 0.03, 1.15, 6), metal, Vector3(0.38 * sx * 0.75, 0.68, 0.38 * sz * 0.75))
	part(_visual_root, cyl(0.43, 0.43, 0.08), metal, Vector3(0, 1.16, 0))
	part(_visual_root, cyl(0.85, 0.12, 0.38, 20), material(Color(0.7, 0.85, 0.9), 0.35, 0.5), Vector3(0, 1.4, 0))
	part(_visual_root, cyl(0.88, 0.88, 0.04, 20), metal, Vector3(0, 1.6, 0))
	if filtered:
		part(_visual_root, cyl(0.12, 0.12, 0.7, 10), material(Color(0.3, 0.9, 0.8), 0.4, 0.2, 0.6), Vector3(0.55, 0.55, 0))
		part(_visual_root, cyl(0.15, 0.15, 0.06, 10), metal, Vector3(0.55, 0.92, 0))
	_water_mesh = part(_visual_root, cyl(0.37, 0.37, 1.0, 20), material(Color(0.25, 0.55, 1.0), 0.15, 0.0, 0.35, 0.8), Vector3(0, 0.12, 0))


func _refresh_visuals() -> void:
	if _water_mesh == null or water_pct == _shown_pct:
		return
	_shown_pct = water_pct
	var h := maxf(0.001, 0.96 * float(water_pct) / PERCENT)
	_water_mesh.visible = water_pct > 0
	_water_mesh.scale = Vector3(1, h, 1)
	_water_mesh.position = Vector3(0, 0.14 + h * 0.5, 0)
