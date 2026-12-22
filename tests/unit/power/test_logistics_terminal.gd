extends NetTest
## Logistics Terminal: what counts as connected, stock snapshots, takes and stores that never lose or
## duplicate an item (full backpack, removed crate, power cut, two players at once), and the screen.

const HOST := "local:host"
const CLIENT := "local:client"
const FAR := Vector3(0, 0, -60)
const GAME_UI := preload("res://ui/game_ui.tscn")


func _solo() -> Session:
	var host := await start_host({}, HOST, true)
	host.world.power.auto_tick = false
	host.world.time_service.paused = true
	host.world.time_service.set_time(0.5)
	return host


func _crate(w: World, at: Vector3, items: Dictionary = {}) -> StorageMachine:
	var m := PowerTestHelper.spawn(w, "storage_crate", at) as StorageMachine
	var inv := w.inventory.get_inventory(m.get_input_inventory_id())
	for id: String in items:
		inv.add(id, int(items[id]))
	w.inventory.server_changed(inv.inventory_id)
	return m


func _terminal(w: World, at: Vector3, lit: bool = true) -> LogisticsTerminal:
	var t := PowerTestHelper.spawn(w, "logistics_terminal", at) as LogisticsTerminal
	if lit:
		PowerTestHelper.spawn(w, "solar_panel", at + Vector3(0, 0, -3))
		w.power.tick(0.1)
		assert_true(t.powered, "terminal has power")
	return t


func _count(w: World, m: Machine, item: String) -> int:
	var inv := w.inventory.get_inventory(m.get_input_inventory_id())
	return inv.count_of(item) if inv != null else 0


## Everything of `item` in every inventory and on the ground.
func _world_total(w: World, item: String) -> int:
	var n := 0
	for inv: Inventory in w.inventory.inventories.values():
		n += inv.count_of(item)
	for id: int in w.inventory.get_pickup_ids():
		var p := w.inventory.get_pickup_info(id)
		if p["item"] == item:
			n += int(p["count"])
	return n


func test_connected_means_same_network_or_within_24_m() -> void:
	var w := (await _solo()).world
	var t := _terminal(w, FAR, false)
	var near := _crate(w, FAR + Vector3(20, 0, 0))
	var lonely := _crate(w, FAR + Vector3(0, 0, -40))
	assert_eq(t.connected_crates(), [near] as Array[StorageMachine], "in range without a wire, out of range is not")
	for i in 5:
		PowerTestHelper.spawn(w, "power_pole", FAR + Vector3(0, 0, -7.0 * (i + 1)))
	assert_true(t.connected_crates().has(lonely), "poles reach the far crate")
	assert_eq(t.connected_crates()[0], near, "nearest first")
	near.on_removed()
	near.queue_free()
	assert_false(t.connected_crates().has(near), "a removed crate is gone at once")


func test_stock_revision_moves_only_on_change() -> void:
	var w := (await _solo()).world
	var t := _terminal(w, FAR)
	var a := _crate(w, FAR + Vector3(3, 0, 0), {"stone": 60})
	_crate(w, FAR + Vector3(6, 0, 0), {"stone": 5, "resin": 2})
	var first := t.get_stock()
	assert_eq(LogisticsTerminal.total_of(first, "stone"), 65)
	assert_eq((first["items"]["stone"] as PackedInt32Array).size(), 4, "two crates listed")
	assert_eq(int(t.get_stock()["rev"]), int(first["rev"]))
	w.inventory.server_changed(a.get_input_inventory_id())
	assert_eq(int(t.get_stock()["rev"]), int(first["rev"]), "nothing really changed")
	w.inventory.server_take(a.get_input_inventory_id(), {"stone": 1})
	assert_eq(int(t.get_stock()["rev"]), int(first["rev"]) + 1)
	assert_eq(LogisticsTerminal.total_of(t.get_stock(), "stone"), 64)


func test_take_is_limited_by_stock_and_space() -> void:
	var w := (await _solo()).world
	var t := _terminal(w, FAR)
	var a := _crate(w, FAR + Vector3(3, 0, 0), {"stone": 30})
	var b := _crate(w, FAR + Vector3(6, 0, 0), {"stone": 30})
	var pack := w.inventory.get_player_inventory(HOST)
	assert_eq(t.server_take(HOST, "stone", 40), 40, "spans crates")
	assert_eq(_count(w, a, "stone"), 0, "nearest crate first")
	assert_eq(_count(w, b, "stone"), 20)
	assert_eq(t.server_take(HOST, "stone", 9999), 20, "never more than is stored")
	assert_eq(pack.count_of("stone"), 60)
	assert_eq(t.server_take(HOST, "stone", -5), 0)
	assert_eq(t.server_take(HOST, "no_such_item", 5), 0)
	# A backpack with room for exactly three.
	pack.clear()
	var stack := Content.get_item("resin").max_stack
	for i in pack.size():
		pack.set_slot(i, "resin", stack)
	pack.set_slot(9, "resin", stack - 3)
	w.inventory.get_inventory(b.get_input_inventory_id()).add("resin", 20)
	assert_eq(t.server_take(HOST, "resin", 20), 3, "only what fits")
	assert_eq(_count(w, b, "resin"), 17, "the rest stays put")
	assert_eq(t.server_take(HOST, "resin", 20), 0)
	assert_eq(w.inventory.get_pickup_ids().size(), 0, "nothing spills on the ground")


func test_deposit_files_matching_stacks_and_spares_the_hotbar() -> void:
	var w := (await _solo()).world
	var t := _terminal(w, FAR)
	var stack := Content.get_item("stone").max_stack
	var a := _crate(w, FAR + Vector3(3, 0, 0))
	var b := _crate(w, FAR + Vector3(6, 0, 0), {"stone": stack - 4})
	var inv_b := w.inventory.get_inventory(b.get_input_inventory_id())
	for i in range(1, inv_b.size()):
		inv_b.set_slot(i, "scrap_metal", 1)
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.set_slot(0, "stone", 10)
	pack.set_slot(10, "stone", 10)
	pack.set_slot(11, "quartz", 7)
	assert_eq(t.server_store(HOST, ""), 10)
	assert_eq(_count(w, b, "stone"), stack, "the crate that holds it fills first")
	assert_eq(_count(w, a, "stone"), 6, "the rest goes to free space")
	assert_eq(int(pack.get_slot(0)["count"]), 10, "hotbar untouched")
	assert_eq(pack.count_of("quartz"), 7, "quartz is stored nowhere, so it stays")
	assert_eq(t.server_store(HOST, "quartz"), 7, "storing it by name works")
	assert_eq(_count(w, a, "quartz"), 7)


func test_requests_need_power_reach_and_sane_arguments() -> void:
	var w := (await _solo()).world
	var at := w.players.get_player_by_key(HOST).global_position
	var t := _terminal(w, at + Vector3(2, 0, 0))
	var c := _crate(w, at + Vector3(4, 0, 0), {"stone": 30})
	for bad: Dictionary in [{}, {"action": 4}, {"action": "take"}, {"action": "take", "item": "stone", "count": "9"},
			{"action": "take", "item": 7, "count": 3}, {"action": "take", "item": "stone", "count": -3}, {"action": "nope"}]:
		assert_ne(t.server_configure(HOST, bad), "", "refused: %s" % bad)
	assert_eq(_count(w, c, "stone"), 30)
	w.power.request_configure(t.entity_id, {"action": "take", "item": "stone", "count": 10})
	assert_eq(_count(w, c, "stone"), 20)
	w.time_service.set_time(0.0)
	w.power.tick(0.1)
	assert_false(t.powered, "night: no solar power")
	watch_signals(t)
	w.power.request_configure(t.entity_id, {"action": "take", "item": "stone", "count": 10})
	assert_eq(_count(w, c, "stone"), 20, "a power cut stops transfers")
	assert_signal_emitted(t, "result_received")


## Random takes and stores by two players while crates are removed, placed and the power flickers.
func test_nothing_is_lost_or_duplicated() -> void:
	var host := await start_host()
	await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	var t := _terminal(w, FAR)
	var rng := RandomNumberGenerator.new()
	rng.seed = 46
	var ids: Array[String] = ["stone", "resin", "pickaxe", "o2_canister"]
	var crates: Array[StorageMachine] = []
	for i in 8:
		crates.append(_crate(w, FAR + Vector3(3 + i * 2, 0, 0), {"stone": 200, "resin": 77, "pickaxe": 2, "o2_canister": 9}))
	var before: Dictionary = {}
	for id: String in ids:
		before[id] = _world_total(w, id)
	for step in 600:
		var key := HOST if rng.randi() % 2 else CLIENT
		var id := ids[rng.randi() % ids.size()]
		match rng.randi() % 8:
			0, 1, 2, 3:
				t.server_configure(key, {"action": "take", "item": id, "count": rng.randi_range(1, 300)})
			4:
				t.server_configure(key, {"action": "store", "item": id})
			5:
				t.server_configure(key, {"action": "deposit"})
			6:
				w.time_service.set_time(0.5 if rng.randi() % 3 else 0.0)
				w.power.tick(0.1)
			7:
				if step % 5 == 0 and crates.size() > 3:
					# Same order as BuildService.server_remove: contents are handed over, then the node goes.
					var gone: StorageMachine = crates.pop_at(rng.randi() % crates.size())
					w.building._rescue_contents(gone, key if rng.randi() % 2 else "")
					gone.on_removed()
					gone.queue_free()
		if step % 60 == 0:
			for check: String in ids:
				assert_eq(_world_total(w, check), before[check], "%s after %d steps" % [check, step])
	for id: String in ids:
		assert_eq(_world_total(w, id), before[id], id)
		for inv: Inventory in w.inventory.inventories.values():
			for s: Dictionary in inv.slots:
				assert_true(s.is_empty() or int(s["count"]) <= Content.get_item(str(s["id"])).max_stack, "no overfull stack")


func test_two_players_cannot_take_the_same_items() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := host.world
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	var at := w.players.get_player_by_key(CLIENT).global_position + Vector3(2, 0, 0)
	var xf := Transform3D(Basis(), at)
	var t := w.power.get_machine(w.building.server_place("logistics_terminal", xf)) as LogisticsTerminal
	var crate := w.power.get_machine(w.building.server_place("storage_crate", xf.translated(Vector3(2, 0, 0))))
	w.building.server_place("solar_panel", xf.translated(Vector3(0, 0, 3)))
	w.inventory.get_inventory(crate.get_input_inventory_id()).add("stone", 30)
	w.inventory.server_changed(crate.get_input_inventory_id())
	w.power.tick(0.1)
	w.players.get_player_by_key(HOST).teleport(at)
	assert_true(await eventually(func() -> bool: return client.world.power.get_machine(t.entity_id) != null, 5.0), "client has it")
	var mirror := client.world.power.get_machine(t.entity_id) as LogisticsTerminal
	var got: Array[Dictionary] = []
	mirror.stock_received.connect(func(s: Dictionary) -> void: got.append(s))
	client.world.power.request_configure(t.entity_id, {"action": "sync", "rev": -1})
	assert_true(await eventually(func() -> bool: return not got.is_empty(), 5.0), "client gets the stock")
	assert_eq(LogisticsTerminal.total_of(got[0], "stone"), 30)
	client.world.power.request_configure(t.entity_id, {"action": "sync", "rev": int(got[0]["rev"])})
	await wait_physics_frames(15)
	assert_eq(got.size(), 1, "an up-to-date client is not sent the stock again")
	client.world.power.request_configure(t.entity_id, {"action": "take", "item": "stone", "count": 20})
	w.power.request_configure(t.entity_id, {"action": "take", "item": "stone", "count": 20})
	var mine := func() -> int: return w.inventory.get_player_inventory(HOST).count_of("stone")
	var theirs := func() -> int: return w.inventory.get_player_inventory(CLIENT).count_of("stone")
	assert_true(await eventually(func() -> bool: return int(mine.call()) + int(theirs.call()) == 30, 5.0), "30 shared out once")
	assert_eq(_count(w, crate, "stone"), 0)
	assert_true(await eventually(func() -> bool:
		return client.world.inventory.get_local_inventory().count_of("stone") == int(theirs.call()), 5.0), "client backpack agrees")
	# The crate disappears while the client's request is under way.
	w.inventory.get_inventory(crate.get_input_inventory_id()).add("resin", 5)
	client.world.power.request_configure(t.entity_id, {"action": "take", "item": "resin", "count": 5})
	w.building.server_remove(crate.entity_id)
	await wait_physics_frames(20)
	assert_eq(_world_total(w, "resin"), 5, "the resin exists exactly once")


func test_forty_crates_stay_cheap() -> void:
	var w := (await _solo()).world
	var t := _terminal(w, FAR)
	var ids: Array = Content.items.keys()
	for i in 45:
		_crate(w, FAR + Vector3(i % 9 * 2 - 9, 0, 3 + i / 9 * 2), {ids[i % ids.size()]: 3, ids[(i * 7) % ids.size()]: 2, "stone": 5})
	assert_eq(t.connected_crates().size(), 45)
	var start := Time.get_ticks_usec()
	var stock := t.get_stock()
	var build_us := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	for i in 1000:
		t.get_stock()
	var idle_us := Time.get_ticks_usec() - start
	gut.p("45 crates: snapshot %d us, 1000 idle polls %d us, %d bytes" % [build_us, idle_us, var_to_bytes(stock).size()])
	assert_lt(build_us, 50000)
	assert_lt(idle_us, 20000, "idle polls do not rebuild anything")
	assert_lt(var_to_bytes(stock).size(), 20000)


func test_screen_searches_filters_takes_and_locates() -> void:
	var host := await _solo()
	var w := host.world
	var ui := GAME_UI.instantiate() as GameUI
	add_child_autofree(ui)
	ui.bind_session(host)
	await wait_physics_frames(3)
	var at := w.get_local_player().global_position
	var t := _terminal(w, at + Vector3(2, 0, 0))
	var all: Dictionary = {}
	for id: String in Content.items:
		all[id] = 1
	var keys: Array = all.keys()
	for i in ceili(keys.size() / 16.0):
		var part: Dictionary = {}
		for id: String in keys.slice(i * 16, i * 16 + 16):
			part[id] = 1
		_crate(w, at + Vector3(4 + i * 2, 0, 0), part)
	t._on_interacted(w.get_local_player())
	var screen := ui.get_current_screen() as LogisticsScreen
	assert_not_null(screen)
	if screen == null:
		return
	screen._process(1.0)
	assert_eq(screen._grid.get_entries().size(), keys.size(), "every stored item is listed")
	assert_eq(screen._grid.visible_ids().size(), StockGrid.COLUMNS * StockGrid.ROWS, "only a window of cells exists")
	screen._grid._bar.value = 2
	assert_eq(screen._grid.visible_ids()[0], str(screen._grid.get_entries()[8][0]), "scrolled by two rows")
	screen._search.text = "copper"
	screen._on_filter_changed()
	assert_eq(screen._grid.get_entries().size(), 3, "ore, ingot, wire")
	screen._filter.select(1 + PdaCatalog.CATEGORY_ORDER.find(ItemDef.Category.RESOURCE))
	screen._on_filter_changed()
	assert_eq(screen._grid.visible_ids(), PackedStringArray(["copper_ore"]))
	screen._select("copper_ore")
	screen._on_take()
	assert_eq(w.inventory.get_local_inventory().count_of("copper_ore"), 1)
	assert_eq(screen._grid.get_entries().size(), 0, "taken out of the list")
	screen._search.text = ""
	screen._on_filter_changed()
	screen._select("stone")
	screen._on_locate()
	assert_null(ui.get_current_screen(), "closed so the markers are visible")
	assert_not_null(t.get_node_or_null(CrateHighlight.NODE_NAME))
	t._on_interacted(w.get_local_player())
	t.on_removed()
	t.queue_free()
	await wait_physics_frames(3)
	screen._process(0.1)
	assert_null(ui.get_current_screen(), "closes when the terminal is dismantled")


func test_stock_registers_seeds_this_peer_never_held() -> void:
	var id := SeedGenes.make_id("bulbstalk_seed", [1, 0, 2, 3])
	SeedGenes.clear_cache()
	assert_false(Content.has_item(id))
	var terminal := autofree(LogisticsTerminal.new()) as LogisticsTerminal
	terminal._receive_stock({"rev": 1, "crates": PackedInt32Array(), "items": {id: PackedInt32Array([1, 2])}})
	assert_true(Content.has_item(id), "a friend's bred seed gets its name and icon")
	SeedGenes.clear_cache()
