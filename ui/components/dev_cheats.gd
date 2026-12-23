class_name DevCheats
extends Node
## Playtest shortcuts, only with the `--cheats` launch flag and only on the host (server-side calls):
##   F6 unlock every blueprint and give a late-game kit   F7 next storm phase
##   F8 skip 6 hours                                       F9 refill health / O2 / food / water
##   F10 spawn the next creature kind in front of you      F11 jump to night
##   F12 freeze / unfreeze creature AI (to look at them up close)
## Keys are fixed (dev tool, not in the input map).

const KIT: Dictionary = {
	"iron_ingot": 20, "glow_crystal": 10, "circuit_board": 8, "copper_wire": 12, "metal_plate": 24,
	"build_tool": 1, "rope": 6, "plant_fiber": 20, "alien_alloy": 4, "resin": 10, "scrap_metal": 30, "stone": 30, "o2_canister": 3,
}
const TIME_SKIP := 0.25
const REFILL: Dictionary = {"health": 1000.0, "oxygen": 1000.0, "hunger": 1000.0, "thirst": 1000.0}
const KEYS: Dictionary = {KEY_F6: "kit", KEY_F7: "storm", KEY_F8: "time", KEY_F9: "refill",
	KEY_F10: "spawn", KEY_F11: "night", KEY_F12: "freeze"}
const SPAWN_DISTANCE := 9.0
const NIGHT_TIME := 0.9
const SPAWN_INDEX_META := "cheat_spawn_index"

var session: Session
var enabled: bool = false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled or not (event is InputEventKey) or not event.is_pressed() or event.is_echo():
		return
	var cmd := str(KEYS.get((event as InputEventKey).physical_keycode, ""))
	if cmd == "" or session == null or session.world == null:
		return
	var msg := run(session.world, session.world.local_player_key(), cmd)
	if msg != "":
		session.world.request_ui("message", {"text": "[cheat] " + msg})
	get_viewport().set_input_as_handled()


## Server only. Returns a short description of what happened ("" = refused).
static func run(world: World, key: String, cmd: String) -> String:
	if world == null or not world.is_server():
		return ""
	match cmd:
		"kit":
			for bp: String in Content.blueprints:
				world.unlocks.server_unlock(key, bp)
			for item: String in KIT:
				world.inventory.server_give(key, item, int(KIT[item]))
			return "all blueprints + late-game kit"
		"storm":
			var next := (world.time_service.storm.phase + 1) % StormCycle.Phase.size()
			world.time_service.server_set_storm(next)
			return "storm: %s" % StormCycle.Phase.keys()[next].to_lower()
		"time":
			world.time_service.set_time(fposmod(world.time_service.get_time_of_day() + TIME_SKIP, 1.0))
			return "time: %s" % world.time_service.get_clock_string()
		"refill":
			world.survival.server_apply_effects(key, REFILL)
			return "stats refilled"
		"spawn":
			return _spawn_next(world)
		"night":
			world.time_service.set_time(NIGHT_TIME)
			return "time: %s" % world.time_service.get_clock_string()
		"freeze":
			world.creatures.ai_enabled = not world.creatures.ai_enabled
			return "creature AI %s" % ("on" if world.creatures.ai_enabled else "frozen")
	return ""


## Spawns creature kinds in turn (alphabetical), SPAWN_DISTANCE in front of the local player.
static func _spawn_next(world: World) -> String:
	var player := world.get_local_player()
	var ids: Array = Content.creatures.keys()
	if player == null or ids.is_empty():
		return ""
	ids.sort()
	var index := int(world.get_meta(SPAWN_INDEX_META, 0)) % ids.size()
	world.set_meta(SPAWN_INDEX_META, index + 1)
	var id := str(ids[index])
	var def := Content.get_creature(id)
	var pos := player.global_position - player.global_transform.basis.z * SPAWN_DISTANCE
	pos.y = world.get_height(pos.x, pos.z) + float(def.params.get("hover", 0.5))
	world.creatures.server_spawn(id, pos)
	return "spawned %s" % def.display_name
