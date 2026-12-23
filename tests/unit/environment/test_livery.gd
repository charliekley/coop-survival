extends GutTest
## The palette exists twice (Blender and GDScript); this keeps the two the same and inside the rules of
## docs/design/ART_LANGUAGE.md.

const BLENDER_PALETTE := "res://tools/blender/livery.py"
const SHARED: Array[String] = ["CERAMIC", "CERAMIC_SHADE", "DARK_METAL", "DARK_PAINT", "STEEL", "ALLOY", "RECESS",
	"RUBBER", "COPPER", "FREIGHT", "ORANGE", "SCREEN", "AMBER", "RED", "WARM_LIGHT", "SCREEN_GLOW", "WEATHER", "PAINT",
	"METAL", "GLASS", "STONE", "STONE_HI", "BRONZE", "BRONZE_HI", "SEAM", "SEAM_GLOW"]
## Pale paint starts to light itself above this weathering (prop.gdshader paint_weather).
const MAX_WEATHER := 0.12


func _blender_values() -> Dictionary:
	var out := {}
	var line := RegEx.create_from_string("(?m)^([A-Z_]+) = \\(?([0-9., ]+)\\)?")
	for m: RegExMatch in line.search_all(FileAccess.get_file_as_string(BLENDER_PALETTE)):
		out[m.get_string(1)] = Array(m.get_string(2).split_floats(",", false))
	return out


func _numbers(value: Variant) -> Array:
	match typeof(value):
		TYPE_COLOR:
			return [value.r, value.g, value.b]
		TYPE_VECTOR2:
			return [value.x, value.y]
	return [value]


func test_blender_and_game_use_the_same_palette() -> void:
	var blender := _blender_values()
	var game := (Livery as Script).get_script_constant_map()
	for key: String in SHARED:
		assert_true(blender.has(key) and game.has(key), "%s is in both palettes" % key)
		if not blender.has(key) or not game.has(key):
			continue
		var want: Array = blender[key]
		var have := _numbers(game[key])
		assert_eq(have.size(), want.size(), key)
		for i in mini(have.size(), want.size()):
			assert_almost_eq(float(have[i]), float(want[i]), 0.0005, "%s[%d]" % [key, i])


func test_props_stay_clean_enough_not_to_light_themselves() -> void:
	assert_true(Livery.WEATHER <= MAX_WEATHER)


func test_building_pieces_use_the_palette() -> void:
	var set_: BuildMaterialSet = load("res://assets/materials/building/building_materials.tres")
	assert_true((set_.panel as StandardMaterial3D).albedo_color.is_equal_approx(Livery.CERAMIC))
	assert_true((set_.trim as StandardMaterial3D).albedo_color.is_equal_approx(Livery.DARK_METAL))
	assert_true((set_.dark as StandardMaterial3D).albedo_color.is_equal_approx(Livery.RUBBER))
	assert_true((set_.accent as StandardMaterial3D).albedo_color.is_equal_approx(Livery.ORANGE))


func test_display_marks_glow_and_paint_does_not() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tint: Color in [StationGeometry.MINT, StationGeometry.PORCELAIN, StationGeometry.GLASS]:
		StationGeometry.paint(st, tint)
		st.add_vertex(Vector3.ZERO)
	var colors: PackedColorArray = st.commit_to_arrays()[Mesh.ARRAY_COLOR]
	assert_almost_eq(colors[0].a, Livery.SCREEN_GLOW, 0.01)
	assert_almost_eq(colors[1].a, 0.0, 0.01)
	assert_almost_eq(colors[2].a, 0.0, 0.01)


func test_the_shade_lift_goes_out_at_night() -> void:
	PropModel.set_night(1.0)
	var mat := PropModel.material(0.15)
	assert_eq(float(mat.get_shader_parameter("night")), 1.0)
	PropModel.set_night(0.0)
	assert_eq(float(mat.get_shader_parameter("night")), 0.0)
