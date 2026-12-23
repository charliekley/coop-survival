extends GutTest
## Names on the map must stay readable where many things stand close together, as at the crash site.


func test_names_keep_clear_of_markers_and_each_other() -> void:
	var map := WorldMap.new()
	add_child_autofree(map)
	map.size = Vector2(400, 400)
	map.set("_font", ThemeDB.fallback_font)
	var spots: Array[Vector2] = [Vector2(200, 200), Vector2(206, 206), Vector2(198, 212), Vector2(210, 196)]
	map.draw.connect(func() -> void:
		map._labels.clear()
		map._marks.clear()
		for p: Vector2 in spots:
			map._mark(p, 6.0)
		for i in spots.size():
			map._place_label("Place %d" % i, spots[i] + Vector2(8, 4), Color.WHITE))
	map.queue_redraw()
	await wait_process_frames(3)
	assert_eq(map._labels.size(), spots.size(), "every name is drawn")
	for i in map._labels.size():
		for m: Rect2 in map._marks:
			assert_false(map._labels[i].intersects(m), "name %d covers a marker" % i)
		for j in i:
			assert_false(map._labels[i].intersects(map._labels[j]), "names %d and %d overlap" % [i, j])
