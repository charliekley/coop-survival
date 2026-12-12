extends NetTest
## Suit colours are per player and networked: a client's choice reaches the host and the other
## clients, late joiners get everyone's colours, and the host only accepts palette colours.

const A_KEY := "local:alice"
const B_KEY := "local:bob"
const C_KEY := "local:carol"


func _sees(s: Session, key: String, color_id: String) -> bool:
	return s.world.players.suit_colors.get(key, "") == color_id


func test_colour_change_reaches_everyone_and_late_joiners() -> void:
	var host := await start_host()
	var a := await join_client(host, A_KEY)
	var b := await join_client(host, B_KEY)
	# Each player sends their profile's colour on joining.
	var own := PlayerService.local_suit_color_setting()
	assert_true(await eventually(func() -> bool: return _sees(host, A_KEY, own) and _sees(b, A_KEY, own)),
		"joining sends the profile's suit colour")
	var seen: Array[String] = []
	b.world.players.suit_color_changed.connect(func(k: String, c: String) -> void: seen.append("%s=%s" % [k, c]))
	a.world.players.request_suit_color("blue")
	assert_true(await eventually(func() -> bool:
		return _sees(host, A_KEY, "blue") and _sees(a, A_KEY, "blue") and _sees(b, A_KEY, "blue")),
		"host and both clients see Alice in blue")
	assert_true(seen.has("%s=blue" % A_KEY), "the change is signalled (avatars recolour on it)")
	assert_eq(b.world.players.color_of(A_KEY), SuitPalette.color("blue"), "markers use the chosen colour")
	host.world.players.request_suit_color("green")
	var c := await join_client(host, C_KEY)
	assert_true(await eventually(func() -> bool:
		return _sees(c, A_KEY, "blue") and _sees(c, "local:host", "green")), "a late joiner gets everyone's colours")


func test_host_rejects_colours_outside_the_palette() -> void:
	var host := await start_host()
	var a := await join_client(host, A_KEY)
	a.world.players.request_suit_color("red")
	assert_true(await eventually(func() -> bool: return _sees(host, A_KEY, "red")))
	a.world.players.request_suit_color("hot_pink")
	await wait_physics_frames(10)
	assert_true(_sees(host, A_KEY, "red") and _sees(a, A_KEY, "red"), "invalid colour ignored")
	assert_false(host.world.players.server_set_suit_color("", "blue"), "unknown player rejected")
