extends GutTest
## Scattered flora models (tools/blender/flora.py): every plant kind has one, with the variant count the
## world was generated with (it re-rolls plant variants if it changes), one surface and a light budget.

const CONFIG: String = "res://game/environment/environment_config.tres"
## Variants per kind: part of every existing world.
const VARIANTS: Dictionary = {"ribbon_grass": 1, "bulb_tree": 3, "mushroom": 2, "coral_fan": 1, "glow_stalk": 1,
	"giant_mushroom": 3, "coral_tree": 2, "tube_cluster": 2, "glow_shrub": 2, "rock_spire": 3, "crystal_cluster": 2}
## Most triangles one variant may have (rock_spire keeps its older model).
const MAX_TRIANGLES: Dictionary = {"ribbon_grass": 100, "bulb_tree": 900, "mushroom": 360, "coral_fan": 280, "glow_stalk": 140,
	"giant_mushroom": 2000, "coral_tree": 2100, "tube_cluster": 1800, "glow_shrub": 950, "rock_spire": 4400, "crystal_cluster": 750}


func test_every_kind_keeps_its_variants_and_budget() -> void:
	var cfg := load(CONFIG) as EnvironmentConfig
	var seen := 0
	for spec: FloraSpec in cfg.flora:
		if not VARIANTS.has(spec.id):
			continue
		seen += 1
		var meshes := FloraScatter.load_model_meshes(spec.mesh_path)
		assert_eq(meshes.size(), int(VARIANTS[spec.id]), "%s variants" % spec.id)
		for m: Mesh in meshes:
			assert_eq(m.get_surface_count(), 1, "%s is one draw call" % spec.id)
			var tris := (m.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			assert_lte(tris, int(MAX_TRIANGLES[spec.id]), "%s triangles" % spec.id)
	assert_eq(seen, VARIANTS.size())
