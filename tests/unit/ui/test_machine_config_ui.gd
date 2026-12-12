extends NetTest
## Machine screen settings: picking an assembler recipe, transfer link ends and sorter filters in the
## UI sends them to the host.

const GAME_UI := preload("res://ui/game_ui.tscn")


func after_each() -> void:
	for n: Node in get_tree().root.get_children():
		if n is GameUI:
			n.queue_free()
	await super.after_each()


func _option(ui: GameUI, name: String) -> OptionButton:
	return ui.get_current_screen().find_child(name, true, false) as OptionButton


func test_assembler_link_and_sorter_settings_from_the_screen() -> void:
	var host := await start_host({}, "local:host", true)
	var ui := GAME_UI.instantiate() as GameUI
	get_tree().root.add_child(ui)
	ui.bind_session(host)
	await wait_physics_frames(3)
	var w := host.world
	var pos := w.get_local_player().global_position + Vector3(2, 0, 0)
	var asm := w.power.get_machine(w.building.server_place("assembler", Transform3D(Basis(), pos))) as AssemblerMachine
	w.request_ui("machine", {"entity_id": asm.entity_id})
	var ob := _option(ui, "RecipeOption")
	assert_not_null(ob, "assembler shows a recipe picker")
	var idx := -1
	for i in ob.item_count:
		if ob.get_item_text(i).begins_with(Content.get_recipe("metal_plate").display_name):
			idx = i
	assert_gt(idx, 0, "known fabricator recipes listed")
	ob.select(idx)
	ob.item_selected.emit(idx)
	assert_true(await eventually(func() -> bool: return asm.get_recipe_id() == "metal_plate", 3.0), "recipe set from the UI")
	var crate := w.power.get_machine(w.building.server_place("storage_crate", Transform3D(Basis(), pos + Vector3(0, 0, 2))))
	var link := w.power.get_machine(w.building.server_place("transfer_link", Transform3D(Basis(), pos + Vector3(0, 0, -2)))) as TransferLinkMachine
	w.request_ui("machine", {"entity_id": link.entity_id})
	assert_not_null(_option(ui, "FromOption"))
	assert_not_null(_option(ui, "ToOption"))
	var sorter := w.power.get_machine(w.building.server_place("auto_sorter", Transform3D(Basis(), pos + Vector3(2, 0, 2)))) as SorterMachine
	w.request_ui("machine", {"entity_id": sorter.entity_id})
	var opts: Array[OptionButton] = []
	for n: Node in ui.get_current_screen().find_children("*", "OptionButton", true, false):
		if (n as OptionButton).has_meta("crate"):
			opts.append(n as OptionButton)
	assert_gt(opts.size(), 0, "one filter per nearby crate")
	opts[0].select(1)
	opts[0].item_selected.emit(1)
	assert_true(await eventually(func() -> bool: return sorter.get_rules().size() == 1, 3.0), "filter set from the UI")
	assert_not_null(crate)
