class_name CollectorMachine
extends FarmMachine
## Water collector (Grounded-style, no power): a dish and tank that fill slowly on their own, faster
## at night and in humid biomes. Walk up to drink (thirst) or, when not thirsty, bottle a pouch.
## MachineDef.params: capacity (units), rate_mult, bottle_item, bottle_cost (units), drink_mult,
## filtered (bool, shows the filter cartridge).

## Models: tools/blender/base_machines.py.
const MODEL := "res://assets/models/power/water_condenser.glb"
const MODEL_FILTERED := "res://assets/models/power/filtered_collector.glb"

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
	var path := MODEL_FILTERED if bool(_param("filtered", false)) else MODEL
	PropModel.add_part(_visual_root, path, "Model")
	PropModel.add_part(_visual_root, path, PropModel.GLASS_MESH, Vector3.ZERO, PropModel.glass_material())
	_water_mesh = part(_visual_root, cyl(0.375, 0.375, 1.0, 20), load(WATER_MATERIAL) as Material, Vector3.ZERO)
	_show_level(PREVIEW_LEVEL)


func _refresh_visuals() -> void:
	if _water_mesh == null or water_pct == _shown_pct:
		return
	_shown_pct = water_pct
	_show_level(float(water_pct) / PERCENT)


func _show_level(fraction: float) -> void:
	var h := maxf(0.001, 0.96 * fraction)
	_water_mesh.visible = fraction > 0.0
	_water_mesh.scale = Vector3(1, h, 1)
	_water_mesh.position = Vector3(0, 0.14 + h * 0.5, 0)
