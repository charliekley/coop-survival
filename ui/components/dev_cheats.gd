class_name DevCheats
extends Node
## Playtest shortcuts, only with the `--cheats` launch flag and only on the host (server-side calls):
##   F6 unlock every blueprint and give a late-game kit   F7 next storm phase
##   F8 skip 6 hours                                       F9 refill health / O2 / food / water
## Keys are fixed (dev tool, not in the input map).

const KIT: Dictionary = {
	"iron_ingot": 20, "glow_crystal": 10, "circuit_board": 8, "copper_wire": 12, "metal_plate": 24,
	"alien_alloy": 4, "resin": 10, "scrap_metal": 30, "stone": 30, "o2_canister": 3,
}
const TIME_SKIP := 0.25
const REFILL: Dictionary = {"health": 1000.0, "oxygen": 1000.0, "hunger": 1000.0, "thirst": 1000.0}
const KEYS: Dictionary = {KEY_F6: "kit", KEY_F7: "storm", KEY_F8: "time", KEY_F9: "refill"}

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
	return ""
