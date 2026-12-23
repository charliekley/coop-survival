class_name LobbyCode
extends RefCounted
## Human-friendly lobby codes. A Steam lobby id is a 64-bit SteamID whose top 32 bits are constant
## for normal lobbies, so the usual code only carries the low 32 bits:
##   short: "LF-" + 7 chars (35 bits) + 1 check char, e.g. "LF-0A1B2C3-7"
##   long : "LG-" + 13 chars (65 bits) + 1 check char  (fallback for unusual ids)
## Alphabet is Crockford base32 (no I, L, O, U); on input O->0 and I/L->1. The check char is a
## odd-position-weighted sum mod 32, which catches every single-character typo and swapped neighbours.

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const BASE: int = 32
const BITS_PER_CHAR: int = 5
const SHORT_PREFIX := "LF"
const LONG_PREFIX := "LG"
const SHORT_CHARS: int = 7
const LONG_CHARS: int = 13
## High 32 bits shared by ordinary public/friends lobbies (universe 1, type chat lobby, lobby flags).
const LOBBY_HIGH_BITS: int = 0x01860000
const LOW_MASK: int = 0xFFFFFFFF
const HIGH_SHIFT: int = 32
const MIN_DECIMAL_ID_DIGITS: int = 10


static func encode(lobby_id: int) -> String:
	if lobby_id <= 0:
		return ""
	if (lobby_id >> HIGH_SHIFT) == LOBBY_HIGH_BITS:
		return _format(SHORT_PREFIX, lobby_id & LOW_MASK, SHORT_CHARS)
	return _format(LONG_PREFIX, lobby_id, LONG_CHARS)


## Returns 0 when the code is malformed or the checksum fails.
static func decode(code: String) -> int:
	var s := code.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if s.length() < 3:
		return 0
	var prefix := s.substr(0, 2)
	var body := s.substr(2).replace("O", "0").replace("I", "1").replace("L", "1")
	var chars: int
	match prefix:
		SHORT_PREFIX:
			chars = SHORT_CHARS
		LONG_PREFIX:
			chars = LONG_CHARS
		_:
			return 0
	if body.length() != chars + 1:
		return 0
	var value: int = 0
	var values: Array[int] = []
	for i in chars:
		var v := ALPHABET.find(body[i])
		if v < 0:
			return 0
		values.append(v)
		value = (value << BITS_PER_CHAR) | v
	var check := ALPHABET.find(body[chars])
	if check < 0 or check != _checksum(values):
		return 0
	if prefix == SHORT_PREFIX:
		return (LOBBY_HIGH_BITS << HIGH_SHIFT) | value
	return value if value > 0 else 0


## Accepts a decimal lobby id or a code; returns 0 if neither parses.
static func parse(text: String) -> int:
	var t := text.strip_edges()
	if t.length() >= MIN_DECIMAL_ID_DIGITS and t.is_valid_int():
		return maxi(0, t.to_int())
	return decode(t)


static func _format(prefix: String, value: int, chars: int) -> String:
	var values: Array[int] = []
	for i in chars:
		var shift := (chars - 1 - i) * BITS_PER_CHAR
		values.append(0 if shift >= 64 else (value >> shift) & (BASE - 1))
	var body := ""
	for v in values:
		body += ALPHABET[v]
	return "%s-%s-%s" % [prefix, body, ALPHABET[_checksum(values)]]


static func _checksum(values: Array[int]) -> int:
	var sum: int = 0
	for i in values.size():
		sum += (2 * i + 1) * values[i]
	return sum % BASE

