extends GutTest


func test_roundtrip_typical_ids() -> void:
	for id: int in [109775241000000001, 109775241234567890, 0x0186000000000001, 0x01860000FFFFFFFF]:
		var code := LobbyCode.encode(id)
		assert_true(code.begins_with("LF-"), code)
		assert_eq(LobbyCode.decode(code), id, code)


func test_roundtrip_unusual_id_uses_long_form() -> void:
	var id := 109775240123456789
	var code := LobbyCode.encode(id)
	assert_true(code.begins_with("LG-"))
	assert_eq(LobbyCode.decode(code), id)


func test_forgiving_input() -> void:
	var id := 109775241000000001
	var code := LobbyCode.encode(id)
	assert_eq(LobbyCode.decode(code.to_lower()), id)
	assert_eq(LobbyCode.decode("  " + code.replace("-", " ") + " "), id)


func test_single_char_typos_detected() -> void:
	var code := LobbyCode.encode(109775241000012345)
	for i in range(3, code.length()):
		if code[i] == "-":
			continue
		for ch in LobbyCode.ALPHABET:
			if ch == code[i]:
				continue
			var bad := code.substr(0, i) + ch + code.substr(i + 1)
			assert_eq(LobbyCode.decode(bad), 0, "typo %s" % bad)


func test_invalid_inputs() -> void:
	assert_eq(LobbyCode.decode(""), 0)
	assert_eq(LobbyCode.decode("LF-123"), 0)
	assert_eq(LobbyCode.decode("XX-0000000-0"), 0)
	assert_eq(LobbyCode.encode(0), "")


func test_parse_decimal_and_code() -> void:
	assert_eq(LobbyCode.parse("109775241000000001"), 109775241000000001)
	assert_eq(LobbyCode.parse(LobbyCode.encode(109775241000000001)), 109775241000000001)
	assert_eq(LobbyCode.parse("hello"), 0)
