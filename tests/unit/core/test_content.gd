extends GutTest
## Guards the data folder: every definition loads and every cross-reference resolves.


func test_content_loads() -> void:
	Content.reload()
	assert_gt(Content.items.size(), 0, "items loaded")


func test_content_validates() -> void:
	Content.reload()
	var errs := Content.validate_all()
	assert_eq(errs.size(), 0, "content errors:\n" + "\n".join(errs))


func test_every_item_and_build_piece_has_a_description() -> void:
	for id: String in Content.items:
		assert_ne((Content.items[id] as ItemDef).description.strip_edges(), "", "item %s needs a description (tooltip)" % id)
	for id: String in Content.build_pieces:
		assert_ne((Content.build_pieces[id] as BuildPieceDef).description.strip_edges(), "", "piece %s needs a description (build menu tooltip)" % id)
