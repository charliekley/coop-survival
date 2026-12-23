class_name SuitPalette
extends RefCounted
## The suit accent colours a player can pick (Settings > Suit colour). The id is what is saved in the
## profile's settings and sent over the network; the host only accepts ids from this list.
## ORANGE is the colour painted on the TRELLIS suit texture, so it is also the shader's reference.

const DEFAULT_ID := "orange"
const IDS: PackedStringArray = ["orange", "blue", "green", "red", "yellow", "purple", "white"]
const COLORS: Array[Color] = [
	Color(0.93, 0.45, 0.15), Color(0.2, 0.48, 0.95), Color(0.3, 0.78, 0.28), Color(0.86, 0.14, 0.14),
	Color(0.98, 0.82, 0.16), Color(0.6, 0.32, 0.92), Color(0.95, 0.95, 0.95),
]


static func is_valid(id: String) -> bool:
	return IDS.has(id)


## Colour of a palette id (the default colour for unknown ids).
static func color(id: String) -> Color:
	var i := IDS.find(id)
	return COLORS[i if i >= 0 else 0]


static func display_name(id: String) -> String:
	return id.capitalize()


## A stable palette id from a player key (used until a player's chosen colour is known).
static func id_for_key(player_key: String) -> String:
	return IDS[absi(hash(player_key)) % IDS.size()]
