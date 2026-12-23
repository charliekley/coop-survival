extends NetTest
## Bred seeds (traits in the item id) and the Genetics Lab: what survives stacks, saves and bad input,
## what growbeds do with the traits, and lab jobs that never lose or duplicate an item.

const HOST := "local:host"
const CLIENT := "local:client"
const FAR := Vector3(0, 0, -60)
const SEED := "bulbstalk_seed"
const GAME_UI := preload("res://ui/game_ui.tscn")


func after_each() -> void:
	await super.after_each()
	SeedGenes.clear_cache()


func _solo() -> World:
	var host := await start_host({}, HOST, true)
	return _calm(host.world)


func _calm(w: World) -> World:
	w.power.auto_tick = false
	w.time_service.paused = true
	w.time_service.set_time(0.5)
	return w


func _lab(w: World, at: Vector3) -> GeneticsLab:
	var lab := PowerTestHelper.spawn(w, "genetics_lab", at) as GeneticsLab
	PowerTestHelper.spawn(w, "solar_panel", at + Vector3(0, 0, -3))
	PowerTestHelper.spawn(w, "solar_panel", at + Vector3(3, 0, -3))
	w.power.tick(0.1)
	assert_true(lab.powered, "lab has power")
	return lab


func _run(w: World, seconds: float) -> void:
	for i in ceili(seconds):
		w.power.tick(1.0)


## Everything of `item` in every inventory and on the ground.
func _total(w: World, item: String) -> int:
	var n := 0
	for inv: Inventory in w.inventory.inventories.values():
		n += inv.count_of(item)
	for id: int in w.inventory.get_pickup_ids():
		var p := w.inventory.get_pickup_info(id)
		n += int(p["count"]) if p["item"] == item else 0
	return n


# --- Seed ids -----------------------------------------------------------------------------------------

func test_ids_carry_traits_and_reject_nonsense() -> void:
	var id := SeedGenes.make_id(SEED, [2, 0, 1, 3])
	assert_eq(id, "bulbstalk_seed~2013")
	assert_eq(SeedGenes.levels(id), [2, 0, 1, 3])
	assert_eq(SeedGenes.base_id(id), SEED)
	assert_eq(SeedGenes.rank(id), 6)
	assert_eq(SeedGenes.make_id(id, [0, 0, 0, 0]), SEED, "no traits is the plain seed, so it stacks with wild ones")
	assert_eq(SeedGenes.make_id(SEED, [9, -4, 0, 0]), "bulbstalk_seed~3000")
	for bad: String in ["bulbstalk_seed~", "bulbstalk_seed~0000", "bulbstalk_seed~4000", "bulbstalk_seed~20", "bulbstalk_seed~20130",
			"bulbstalk_seed~2x13", "stone~1111", "~1111", "bulbstalk_seed~1111~1", "nope~1111"]:
		SeedGenes.ensure(bad)
		assert_false(Content.has_item(bad), "not an item: %s" % bad)
		assert_eq(SeedGenes.levels(bad), [0, 0, 0, 0])
	SeedGenes.ensure(id)
	var def := Content.get_item(id)
	assert_not_null(def)
	assert_eq(def.max_stack, Content.get_item(SEED).max_stack)
	assert_ne(Content.get_item(SEED).id, id, "the wild definition is untouched")
	SeedGenes.clear_cache()
	assert_false(Content.has_item(id))


func test_lines_never_merge_and_survive_a_save() -> void:
	var inv := Inventory.new("x", 6)
	inv.add("bulbstalk_seed~1000", 3)
	inv.add("bulbstalk_seed~0100", 3)
	inv.add(SEED, 3)
	inv.add("bulbstalk_seed~1000", 2)
	assert_eq(inv.to_counts(), {"bulbstalk_seed~1000": 5, "bulbstalk_seed~0100": 3, SEED: 3})
	var text := JSON.stringify(inv.to_data())
	SeedGenes.clear_cache()
	var back := Inventory.new("y", 6)
	back.load_data(JSON.parse_string(text))
	assert_eq(back.to_counts(), inv.to_counts())
	assert_eq(Content.item_name("bulbstalk_seed~1000"), Content.item_name(SEED) + " +1", "known again after loading")


func test_odds_add_up_and_the_roll_follows_them() -> void:
	for a in SeedGenes.MAX_LEVEL + 1:
		for b in SeedGenes.MAX_LEVEL + 1:
			var sum := 0.0
			for o: Array in SeedGenes.odds(a, b):
				sum += float(o[1])
				assert_between(int(o[0]), 0, SeedGenes.MAX_LEVEL)
			assert_almost_eq(sum, 1.0, 0.0001)
	var rng := RandomNumberGenerator.new()
	rng.seed = 49
	var table := SeedGenes.cross_odds("bulbstalk_seed~2030", "bulbstalk_seed~1030")
	var better := 0
	var sparks := 0
	for i in 4000:
		var got := SeedGenes.roll(table, rng)
		better += int(got[0] == 2)
		sparks += int(got[1] == 1)
		if got[2] != 3 or got[0] < 1:
			fail_test("rolled something the table does not offer: %s" % [got])
	assert_almost_eq(better / 4000.0, SeedGenes.BETTER_PARENT, 0.03)
	assert_almost_eq(sparks / 4000.0, SeedGenes.SPARK_WILD, 0.02)
	assert_eq(SeedGenes.sample_odds("bulbstalk_seed~2000", SeedGenes.Trait.YIELD)[0], [[2, 1.0]], "samples stop at level 2")


# --- Growbed --------------------------------------------------------------------------------------------

func _bed(w: World, seed_item: String, at: Vector3) -> GrowbedMachine:
	var bed := PowerTestHelper.spawn(w, "growbed_large", at) as GrowbedMachine
	bed.light_override = true
	bed.water = 50.0
	bed._ensure_plots()
	bed.plots[0] = {"seed": seed_item, "growth": 0.0}
	return bed


func test_growbeds_honour_every_trait() -> void:
	var w := await _solo()
	var cfg := load(FarmConfig.CONFIG_PATH) as FarmConfig
	var crop := cfg.get_crop(SEED)
	var wild := _bed(w, SEED, FAR)
	var fast := _bed(w, "bulbstalk_seed~0200", FAR + Vector3(4, 0, 0))
	var thrifty := _bed(w, "bulbstalk_seed~0020", FAR + Vector3(8, 0, 0))
	var hardy := _bed(w, "bulbstalk_seed~0002", FAR + Vector3(12, 0, 0))
	for bed: GrowbedMachine in [wild, fast, thrifty, hardy]:
		bed.machine_tick(90.0)
	assert_almost_eq(float(wild.plots[0]["growth"]), 90.0 / crop.grow_seconds, 0.001)
	assert_almost_eq(float(fast.plots[0]["growth"]), 1.5 * 90.0 / crop.grow_seconds, 0.001)
	assert_almost_eq(50.0 - thrifty.water, (50.0 - wild.water) * 0.5, 0.001)
	for bed: GrowbedMachine in [wild, hardy]:
		bed.light_override = false
		bed._light_timer = 0.0
		bed.plots[0]["growth"] = 0.0
		bed.machine_tick(90.0)
	assert_eq(float(wild.plots[0]["growth"]), 0.0, "wild plants stop in the dark")
	assert_almost_eq(float(hardy.plots[0]["growth"]), 0.5 * 90.0 / crop.grow_seconds, 0.001)
	assert_string_contains(hardy.status_text, "Hardy")
	# Harvest: bonus crop, and the line breeds true.
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	var rich := _bed(w, "bulbstalk_seed~3000", FAR + Vector3(16, 0, 0))
	rich.plots[0]["growth"] = 1.0
	assert_true(rich.server_harvest(HOST))
	assert_eq(pack.count_of(crop.harvest_item), crop.harvest_count + cfg.bonus_harvest(crop, 3))
	assert_eq(pack.count_of("bulbstalk_seed~3000"), crop.seed_return)
	assert_eq(pack.count_of(SEED), 0)
	# Save and reload keeps the line, a malformed one becomes a free plot or a wild plant, never an error.
	hardy.deserialize_entity(JSON.parse_string(JSON.stringify(hardy.serialize_entity())))
	assert_eq(hardy.plots[0]["seed"], "bulbstalk_seed~0002")
	hardy.deserialize_entity({"plots": [{"seed": "rock~9999", "growth": 0.5}, {}]})
	assert_true(hardy.plots[0].is_empty())


# --- Lab ------------------------------------------------------------------------------------------------

func test_study_then_teach_a_trait() -> void:
	var w := await _solo()
	var lab := _lab(w, FAR)
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.add(SEED, 1)
	pack.add("spore_sac", 3)
	pack.add("bio_paste", 2)
	assert_eq(lab._handle(HOST, {"action": "cross", "a": SEED, "b": "spore_sac"}), "Study Spore Sac first")
	assert_eq(lab._handle(HOST, {"action": "study", "a": "spore_sac"}), "")
	assert_eq(lab._handle(HOST, {"action": "study", "a": "spore_sac"}), "The lab is busy")
	assert_eq(_total(w, "spore_sac"), 3, "held by the lab, not gone")
	_run(w, 10.0)
	assert_eq(lab.get_studied(), ["spore_sac"])
	assert_eq(_total(w, "spore_sac"), 2, "used up by the study")
	assert_eq(lab._handle(HOST, {"action": "study", "a": "spore_sac"}), "Already studied")
	assert_eq(lab._handle(HOST, {"action": "cross", "a": SEED, "b": "spore_sac"}), "")
	assert_eq(pack.count_of(SEED), 1, "the parent stays in the backpack")
	_run(w, 32.0)
	assert_true(lab.get_job().is_empty())
	assert_eq(_total(w, "spore_sac"), 1)
	assert_eq(_total(w, "bio_paste"), 1)
	var got := lab.get_last_result()
	assert_true(got in [SEED, "bulbstalk_seed~1000"], got)
	var out := w.inventory.get_inventory(lab.get_output_inventory_id())
	assert_eq(out.count_of(got), 2)
	assert_eq(lab._handle(HOST, {"action": "collect"}), "")
	assert_true(out.is_empty())
	assert_eq(pack.count_of(got), 3 if got == SEED else 2)


func test_bad_requests_change_nothing() -> void:
	var w := await _solo()
	var lab := _lab(w, FAR)
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.add(SEED, 2)
	pack.add("lumen_spore", 1)
	pack.add("bulbstalk_seed~2000", 1)
	pack.add("bio_paste", 1)
	var before := pack.to_counts()
	for bad: Dictionary in [{}, {"action": 3}, {"action": "cross"}, {"action": "cross", "a": 4, "b": []}, {"action": "study", "a": "stone"},
			{"action": "study", "a": null}, {"action": "cross", "a": SEED, "b": "lumen_spore"}, {"action": "cross", "a": SEED, "b": "bulbstalk_seed~3333"},
			{"action": "cross", "a": "bulbstalk_seed~3333", "b": SEED}, {"action": "cross", "a": SEED, "b": "stone"}, {"action": "nope"}]:
		assert_ne(lab._handle(HOST, bad), "", "refused: %s" % bad)
	assert_eq(pack.to_counts(), before)
	pack.remove("bio_paste", 1)
	assert_eq(lab._handle(HOST, {"action": "cross", "a": SEED, "b": SEED}), "Needs 1 Bio-Paste")
	assert_true(lab.get_job().is_empty())
	# A damaged save cannot leave the lab stuck.
	lab.deserialize_entity({"settings": {"job": {"kind": "cross", "a": "rock", "b": 5}, "studied": "x"}, "progress": 0.7})
	assert_true(lab.get_job().is_empty())
	assert_eq(lab.get_studied(), [])
	lab.machine_tick(1.0)


func test_power_cut_full_output_and_cancel() -> void:
	var w := await _solo()
	var lab := _lab(w, FAR)
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.add("bulbstalk_seed~3000", 1)
	pack.add("bulbstalk_seed~3333", 1)
	pack.add("bio_paste", 3)
	var job := {"action": "cross", "a": "bulbstalk_seed~3333", "b": "bulbstalk_seed~3333"}
	assert_eq(lab._handle(HOST, job), "")
	_run(w, 10.0)
	var halfway := lab.progress
	w.time_service.set_time(0.0)
	_run(w, 40.0)
	assert_false(lab.powered)
	assert_eq(lab.progress, halfway, "waits for power, keeps its progress")
	assert_eq(lab._handle(HOST, {"action": "cancel"}), "", "cancelling works without power")
	assert_eq(pack.count_of("bio_paste"), 3, "materials come back")
	assert_eq(lab._handle(HOST, job), "No power")
	w.time_service.set_time(0.5)
	w.power.tick(0.1)
	# Save in the middle of a job, load it into a fresh state.
	assert_eq(lab._handle(HOST, job), "")
	_run(w, 5.0)
	var saved: Variant = JSON.parse_string(JSON.stringify(lab.serialize_entity()))
	lab.settings_text = ""
	lab.progress = 0.0
	lab.deserialize_entity(saved)
	assert_eq(str(lab.get_job()["a"]), "bulbstalk_seed~3333")
	assert_gt(lab.progress, 0.0)
	# Both output slots taken: the finished job waits and rolls once there is room.
	var out := w.inventory.get_inventory(lab.get_output_inventory_id())
	out.set_slot(0, "stone", 1)
	out.set_slot(1, "stone", 1)
	_run(w, 60.0)
	assert_false(lab.get_job().is_empty())
	assert_eq(lab.status_text, "Collect the finished seeds")
	out.clear()
	_run(w, 1.0)
	assert_eq(out.count_of("bulbstalk_seed~3333"), 2, "two perfect parents breed true")
	assert_eq(_total(w, "bio_paste"), 2)
	# A full backpack leaves the seeds in the lab.
	pack.clear()
	for i in pack.size():
		pack.set_slot(i, "pickaxe", 1)
	assert_eq(lab._handle(HOST, {"action": "collect"}), "Backpack full")
	assert_eq(out.count_of("bulbstalk_seed~3333"), 2)
	assert_eq(w.inventory.get_pickup_ids().size(), 0)


func test_dismantling_mid_job_returns_the_materials() -> void:
	var w := await _solo()
	var at := w.get_local_player().global_position + Vector3(2, 0, 0)
	var lab := w.power.get_machine(w.building.server_place("genetics_lab", Transform3D(Basis(), at))) as GeneticsLab
	lab.powered = true
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.add(SEED, 1)
	pack.add("bio_paste", 1)
	assert_eq(lab._handle(HOST, {"action": "cross", "a": SEED, "b": SEED}), "")
	assert_eq(pack.count_of("bio_paste"), 0)
	w.building.server_remove(lab.entity_id)
	await wait_physics_frames(3)
	assert_eq(_total(w, "bio_paste"), 1)


func test_friend_breeds_and_a_late_joiner_knows_the_seed() -> void:
	var host := await start_host()
	var client := await join_client(host)
	var w := _calm(host.world)
	var at := w.players.get_player_by_key(CLIENT).global_position + Vector3(2, 0, 0)
	var xf := Transform3D(Basis(), at)
	var lab := w.power.get_machine(w.building.server_place("genetics_lab", xf)) as GeneticsLab
	w.building.server_place("solar_panel", xf.translated(Vector3(0, 0, 3)))
	w.building.server_place("solar_panel", xf.translated(Vector3(3, 0, 3)))
	w.power.tick(0.1)
	assert_true(lab.powered)
	w.inventory.server_give(CLIENT, "bulbstalk_seed~3330", 1)
	w.inventory.server_give(CLIENT, "bio_paste", 1)
	var theirs := client.world.inventory
	assert_true(await eventually(func() -> bool: return client.world.power.get_machine(lab.entity_id) != null, 5.0))
	assert_true(await eventually(func() -> bool: return theirs.get_local_inventory().count_of("bulbstalk_seed~3330") == 1, 5.0))
	var mirror := client.world.power.get_machine(lab.entity_id) as GeneticsLab
	watch_signals(mirror)
	client.world.power.request_configure(lab.entity_id, {"action": "cross", "a": "bulbstalk_seed~3330", "b": SEED})
	assert_true(await eventually(func() -> bool: return get_signal_emit_count(mirror, "refused") == 1, 5.0), "told why not")
	client.world.power.request_configure(lab.entity_id, {"action": "cross", "a": "bulbstalk_seed~3330", "b": "bulbstalk_seed~3330"})
	assert_true(await eventually(func() -> bool: return not mirror.get_job().is_empty(), 5.0), "everyone sees the job")
	_run(w, 32.0)
	client.world.power.request_configure(lab.entity_id, {"action": "collect"})
	var bred := lab.get_last_result()
	assert_true(bred.begins_with("bulbstalk_seed~333"), bred)
	assert_true(await eventually(func() -> bool: return theirs.get_local_inventory().count_of(bred) >= 2, 5.0))
	assert_eq(_total(w, "bio_paste"), 0)
	assert_true(await eventually(func() -> bool: return mirror.get_last_result() == bred, 5.0))
	var late := await join_client(host, "local:late")
	assert_true(await eventually(func() -> bool: return late.world.power.get_machine(lab.entity_id) != null, 5.0))
	assert_eq((late.world.power.get_machine(lab.entity_id) as GeneticsLab).get_last_result(), bred)


func test_screen_shows_the_odds_the_host_rolls() -> void:
	var host := await start_host({}, HOST, true)
	var w := _calm(host.world)
	var ui := GAME_UI.instantiate() as GameUI
	add_child_autofree(ui)
	ui.bind_session(host)
	await wait_physics_frames(3)
	var lab := _lab(w, w.get_local_player().global_position + Vector3(2, 0, 0))
	var pack := w.inventory.get_player_inventory(HOST)
	pack.clear()
	pack.add("bulbstalk_seed~2000", 2)
	pack.add("bulbstalk_seed~0100", 1)
	pack.add("lumen_spore", 1)
	pack.add("water_bulb", 2)
	pack.add("bio_paste", 2)
	pack.add("stone", 9)
	w.inventory.server_changed(pack.inventory_id)
	lab._on_interacted(w.get_local_player())
	var screen := ui.get_current_screen() as GeneticsScreen
	assert_not_null(screen)
	if screen == null:
		return
	assert_eq(screen._grid.visible_ids(), PackedStringArray(["bulbstalk_seed~2000", "bulbstalk_seed~0100", "lumen_spore", "water_bulb"]))
	assert_true(screen._action.disabled)
	screen._pick("bulbstalk_seed~2000")
	screen._pick("bulbstalk_seed~0100")
	assert_false(screen._action.disabled, screen._action.text)
	assert_eq((screen._rows[0]["odds"] as Label).text, "65% level 2  /  35% level 0")
	screen._pick("lumen_spore")
	assert_eq([screen._a, screen._b], ["lumen_spore", ""], "another plant starts over")
	screen._pick("water_bulb")
	screen._on_action()
	assert_eq(str(lab.get_job().get("kind", "")), "study")
	screen._process(0.1)
	assert_true(screen._action.disabled)
	_run(w, 10.0)
	screen._process(0.1)
	assert_eq(screen._b, "water_bulb", "what was just learned becomes parent B")
	assert_eq((screen._rows[2]["odds"] as Label).text, "65% level 1  /  35% level 0")
	screen._on_action()
	_run(w, 32.0)
	screen._process(0.1)
	assert_false(screen._collect.disabled)
	screen._collect.pressed.emit()
	assert_true(screen._collect.disabled)
	lab.on_removed()
	lab.queue_free()
	await wait_physics_frames(3)
	screen._process(0.1)
	assert_null(ui.get_current_screen(), "closes when the lab is dismantled")
