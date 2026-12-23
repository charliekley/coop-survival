extends NetTest
## Heat gear (host-authoritative): a suit-layer heat_resist and a thermal tonic scale vent heat damage,
## the client sees its resistance in the HUD line, the Tender mantle eases thin air, old equipment
## inventories grow the new layer slot, and the tonic timer survives a save.

const CKEY := "local:client"
const WEAVE := "heat_shield_weave"
const MANTLE := "tender_mantle"
const TONIC := "thermal_tonic"
const STEP_S := 2.0
const LAYER_SLOT := 2


func _move_client(host: Session, client: Session, pos: Vector3) -> void:
	client.world.players.get_local_player().teleport(pos)
	await eventually(func() -> bool:
		var p := host.world.players.get_player_by_key(CKEY)
		return p != null and p.global_position.distance_to(pos) < 3.0)


func _setup() -> Array:
	var host := await start_host()
	var client := await join_client(host, CKEY)
	await wait_physics_frames(5)
	host.world.survival.time_scale = 0.0
	return [host, client]


## Health lost over STEP_S seconds standing on a vent.
func _burn(sv: SurvivalService) -> float:
	sv.server_apply_effects(CKEY, {"health": 100.0})
	var hp := float(sv.get_stats(CKEY)["health"])
	sv.server_tick(STEP_S)
	sv.server_flush()
	return hp - float(sv.get_stats(CKEY)["health"])


func _equip_layer(host: Session, item_id: String) -> void:
	var equip := host.world.inventory.get_inventory(InventoryService.equip_inv_id(CKEY))
	equip.set_slot(InventoryService.EQUIP_SLOTS.find("layer"), item_id, 1 if item_id != "" else 0)
	host.world.inventory.server_changed(equip.inventory_id)


func test_layer_slot_holds_heat_gear() -> void:
	assert_eq(InventoryService.EQUIP_SLOTS.find("layer"), LAYER_SLOT, "layer slot comes after tank and suit")
	for id: String in [WEAVE, MANTLE]:
		var def := Content.get_item(id)
		assert_eq(def.equip_slot, "layer")
		assert_between(def.get_stat("heat_resist"), 0.0, 1.0)
	assert_lt(Content.get_item(WEAVE).get_stat("heat_resist"), Content.get_item(MANTLE).get_stat("heat_resist"),
			"the mantle is the upgrade")
	assert_gt(Content.get_item(MANTLE).get_stat("heat_resist"), 0.9, "near-full")


func test_heat_resist_scales_damage_and_client_sees_it() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var client: Session = pair[1]
	var sv := host.world.survival
	var v: Vector3 = host.world.environment.get_vent_sites()[0]
	await _move_client(host, client, v + Vector3(1.0, 1.5, 0.0))
	var bare := _burn(sv)
	assert_almost_eq(bare, STEP_S * sv.config.vent_heat_damage_per_s, 0.5, "unshielded")
	# The client equips the weave through the normal request path.
	host.world.inventory.server_give(CKEY, WEAVE, 1)
	var inv := host.world.inventory.get_player_inventory(CKEY)
	await eventually(func() -> bool: return client.world.inventory.get_local_inventory().count_of(WEAVE) == 1)
	var slot := -1
	for i in inv.size():
		if str(inv.get_slot(i).get("id", "")) == WEAVE:
			slot = i
	client.world.inventory.request_equip(slot)
	assert_true(await eventually(func() -> bool: return sv.get_heat_resist(CKEY) > 0.0), "equipped on the host")
	var resist := Content.get_item(WEAVE).get_stat("heat_resist")
	assert_almost_eq(sv.get_heat_resist(CKEY), resist, 0.001)
	assert_almost_eq(_burn(sv), bare * (1.0 - resist), 0.3, "weave scales the damage")
	assert_true(await eventually(func() -> bool:
		var st := client.world.survival.get_local_stats()
		return absf(float(st.get(SurvivalService.STAT_HEAT_RESIST, 0.0)) - resist) < 0.001), "client sees its resistance")
	var lines := client.world.survival.hazard_lines(client.world.survival.get_local_stats())
	assert_eq(lines.size(), 1)
	assert_true(lines[0].begins_with("Extreme heat"), "heat still shows")
	assert_string_contains(lines[0], "%d%%" % roundi(resist * 100.0))
	# A thermal tonic stacks multiplicatively on top.
	sv.server_apply_effects(CKEY, (Content.get_item(TONIC) as ItemDef).consume_effects)
	var both := 1.0 - (1.0 - resist) * (1.0 - sv.config.heat_guard_resist)
	assert_almost_eq(sv.get_heat_resist(CKEY), both, 0.001)
	assert_almost_eq(_burn(sv), bare * (1.0 - both), 0.3, "tonic + weave")
	# The mantle: near-full.
	(sv._stats[CKEY] as Dictionary)[SurvivalModel.HEAT_GUARD] = 0.0
	_equip_layer(host, MANTLE)
	assert_lt(_burn(sv), bare * 0.1, "mantle takes almost all of it")


func test_tonic_wears_off_and_survives_a_save() -> void:
	var host := await start_host()
	var sv := host.world.survival
	sv.time_scale = 0.0
	var key := "local:host"
	var effects := (Content.get_item(TONIC) as ItemDef).consume_effects
	sv.server_apply_effects(key, effects)
	var guard := float(effects[SurvivalModel.HEAT_GUARD])
	assert_almost_eq(sv.get_heat_resist(key), sv.config.heat_guard_resist, 0.001)
	sv.server_tick(10.0)
	assert_almost_eq(float(sv.get_stats(key)[SurvivalModel.HEAT_GUARD]), guard - 10.0, 0.01, "counts down")
	assert_eq(host.world.save_service.save_now(), OK)
	host.shutdown(false)
	await wait_physics_frames(5)
	var host2 := await start_host({"new": false})
	var sv2 := host2.world.survival
	assert_almost_eq(float(sv2.get_stats(key)[SurvivalModel.HEAT_GUARD]), guard - 10.0, 0.5, "saved (the reloaded host ticks a few frames)")
	sv2.time_scale = 0.0
	sv2.server_tick(guard)
	assert_eq(sv2.get_heat_resist(key), 0.0, "worn off")


func test_mantle_eases_thin_air() -> void:
	var pair := await _setup()
	var host: Session = pair[0]
	var sv := host.world.survival
	assert_eq(sv.get_thin_air_resist(CKEY), 0.0)
	_equip_layer(host, MANTLE)
	assert_almost_eq(sv.get_thin_air_resist(CKEY), Content.get_item(MANTLE).get_stat("thin_air_resist"), 0.001)


func test_old_equipment_inventories_grow_the_layer_slot() -> void:
	var host := await start_host()
	var w := host.world
	var eid := InventoryService.equip_inv_id(CKEY)
	var old := Inventory.new(eid, 2)
	old.set_slot(0, "o2_tank", 1)
	w.inventory.inventories[eid] = old
	var client := await join_client(host, CKEY)
	assert_eq(w.inventory.get_inventory(eid).size(), InventoryService.EQUIP_SLOTS.size(), "grown")
	assert_eq(str(w.inventory.get_inventory(eid).get_slot(0)["id"]), "o2_tank", "kept the tank")
	assert_true(await eventually(func() -> bool:
		var inv := client.world.inventory.get_inventory(eid)
		return inv != null and inv.size() == InventoryService.EQUIP_SLOTS.size()), "client gets three slots")
