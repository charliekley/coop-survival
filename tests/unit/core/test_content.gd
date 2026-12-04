extends GutTest
## Guards the data folder: every definition loads and every cross-reference resolves.


func test_content_loads() -> void:
	Content.reload()
	assert_gt(Content.items.size(), 0, "items loaded")


func test_content_validates() -> void:
	Content.reload()
	var errs := Content.validate_all()
	assert_eq(errs.size(), 0, "content errors:\n" + "\n".join(errs))
