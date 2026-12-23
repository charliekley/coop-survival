extends GutTest
## The generated machine models (tools/blender/base_machines.py, machines.py) keep what the scenes and
## scripts rely on: a one-surface body per part, named moving parts, a status light and collision, and
## a size an integrated GPU can draw many of.

const DIR := "res://assets/models/power/"
const MAX_TRIANGLES := 5200
const MAX_SMALL_TRIANGLES := 2000
const SMALL: Array[String] = ["power_pole", "transfer_link", "storage_crate"]
## Scene -> parts that code or MachineFx moves.
const PARTS: Dictionary[String, Array] = {
	"storage_crate": [], "fabricator": [], "smelter": ["Gate"], "field_cooker": [], "solar_panel": [],
	"battery": ["Charge"], "biomass_generator": [], "power_pole": [], "oxygenator": ["Fan"],
	"signal_array": [], "auto_extractor": ["Drill"], "bioreactor": ["Stirrer", "Glass"],
	"chem_lab": ["Centrifuge"], "arc_furnace": ["Gate"], "wind_turbine": ["Rotor"],
	"geothermal_tap": ["Turbine"], "power_cell_charger": [], "assembler": ["Arm"],
	"transfer_link": ["Ring"], "auto_sorter": ["Drum"],
}
const SMALL_PIECES: Array[String] = ["beacon", "glow_lamp", "o2_tether"]


func _triangles(node: Node) -> int:
	var total := 0
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		assert_eq(mi.mesh.get_surface_count(), 1, "%s/%s draws in one call" % [node.name, mi.name])
		total += mi.mesh.get_faces().size() / 3
	return total


func test_machine_scenes_keep_parts_light_and_collision() -> void:
	for id: String in PARTS:
		var scene: Node = (load(DIR + id + ".tscn") as PackedScene).instantiate()
		assert_not_null(scene.get_node_or_null("StatusLight"), id + " status light")
		assert_gt(scene.find_children("*", "CollisionShape3D", true, false).size(), 0, id + " collision")
		for part: String in PARTS[id]:
			assert_not_null(scene.get_node_or_null(part), "%s part %s" % [id, part])
		for fx: Node in scene.find_children("*", "Node3D", true, false):
			if fx is MachineFx and (fx as MachineFx).cycle != MachineFx.Cycle.FREE:
				assert_not_null(fx.get_node_or_null((fx as MachineFx).spin_path), id + " drives a part")
		scene.free()


func test_models_fit_the_triangle_budget() -> void:
	for id: String in PARTS:
		var model: Node = (load(DIR + id + ".glb") as PackedScene).instantiate()
		var limit := MAX_SMALL_TRIANGLES if SMALL.has(id) else MAX_TRIANGLES
		assert_between(_triangles(model), 1, limit, id)
		for part: String in PARTS[id]:
			assert_not_null(model.find_child(part, true, false), "%s.glb has %s" % [id, part])
		model.free()
	for id: String in SMALL_PIECES:
		var piece: Node = (load("res://assets/models/building/" + id + ".glb") as PackedScene).instantiate()
		assert_between(_triangles(piece), 1, MAX_SMALL_TRIANGLES, id)
		piece.free()
