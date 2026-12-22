extends GutTest
## The charge in the item id: round trips, never gains, and nonsense ids stay nonsense.


func after_each() -> void:
	DroneCharge.clear_cache()


func test_ids_round_trip_in_steps() -> void:
	assert_eq(DroneCharge.make_id(1.0), "recon_drone")
	assert_eq(DroneCharge.make_id(0.0), "recon_drone#0")
	for n in range(0, 100, DroneCharge.STEP):
		var id := DroneCharge.make_id(n / 100.0)
		assert_eq(DroneCharge.percent_of(id), n, id)
		assert_eq(DroneCharge.base_id(id), "recon_drone")


func test_rounding_never_gains() -> void:
	for i in 101:
		assert_lte(DroneCharge.percent_of(DroneCharge.make_id(i / 100.0)), i)


func test_malformed_ids_are_not_drones() -> void:
	for id: String in ["recon_drone#", "recon_drone#7", "recon_drone#05", "recon_drone#-5", "recon_drone#100", "recon_drone#5x",
			"recon_drone#+5", "recon_drone_2", "wood#35", "#35", ""]:
		assert_false(DroneCharge.is_drone(id), id)
		DroneCharge.ensure(id)
		assert_false(Content.items.has(id) and id != "", id)
	assert_eq(DroneCharge.make_id(NAN), "recon_drone#0")


func test_a_used_drone_is_a_real_item() -> void:
	var inv := Inventory.new("x", 4)
	assert_eq(inv.add("recon_drone#35", 1), 0)
	var def := Content.get_item("recon_drone#35")
	assert_not_null(def)
	assert_eq(def.tool_kind, DroneService.TOOL_KIND)
	assert_eq(def.max_stack, 1)
	assert_string_contains(def.display_name, "35%")
	assert_eq(inv.add("recon_drone#40", 1), 0)
	assert_eq(HeldItemModels.model_path(def), "res://assets/models/items/recon_drone.glb")


func test_card_states_the_rule() -> void:
	assert_string_contains(Content.get_item("recon_drone").description, "cannot gather, fight, open or scan")
