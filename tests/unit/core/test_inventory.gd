extends GutTest


func test_add_stacks_and_overflow() -> void:
	var inv := Inventory.new("t", 2)
	# Unknown items default to a stack of 99.
	assert_eq(inv.add("thing", 150), 0)
	assert_eq(inv.count_of("thing"), 150)
	assert_eq(inv.add("thing", 100), 52, "only 48 more fit")
	assert_eq(inv.count_of("thing"), 198)


func test_remove_all_is_atomic() -> void:
	var inv := Inventory.new("t", 4)
	inv.add("a", 3)
	inv.add("b", 1)
	assert_false(inv.remove_all({"a": 2, "b": 2}))
	assert_eq(inv.count_of("a"), 3, "nothing removed when one item is short")
	assert_true(inv.remove_all({"a": 2, "b": 1}))
	assert_eq(inv.to_counts(), {"a": 1})


func test_roundtrip_data() -> void:
	var inv := Inventory.new("player:x", 3)
	inv.add("a", 5)
	var copy := Inventory.new("", 0)
	copy.load_data(JSON.parse_string(JSON.stringify(inv.to_data())))
	assert_eq(copy.inventory_id, "player:x")
	assert_eq(copy.size(), 3)
	assert_eq(copy.count_of("a"), 5)


func test_sort_range_merges_and_orders() -> void:
	var inv := Inventory.new("t", 6)
	inv.set_slot(0, "zeta", 1)       # outside the range: untouched
	inv.set_slot(2, "beta", 3)
	inv.set_slot(3, "alpha", 2)
	inv.set_slot(5, "beta", 4)
	inv.sort_range(1, 6, func(id: String) -> String: return id)
	assert_eq(inv.get_slot(0), {"id": "zeta", "count": 1})
	assert_eq(inv.get_slot(1), {"id": "alpha", "count": 2})
	assert_eq(inv.get_slot(2), {"id": "beta", "count": 7})
	assert_true(inv.is_slot_empty(3) and inv.is_slot_empty(4) and inv.is_slot_empty(5))
