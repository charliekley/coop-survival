extends Node
## Regenerate after editing a solid rock model. Preserve the original simplified
## convex shapes for both client and server, including their full float precision.
func _ready() -> void:
	var settings := load("res://game/environment/environment_config.tres") as EnvironmentConfig
	var paths: Array[String] = [PoiBuilder.BOULDER_MODEL]
	for spec: RockSpec in settings.rocks:
		if spec.collision == RockSpec.CollisionKind.CONVEX and not paths.has(spec.mesh_path):
			paths.append(spec.mesh_path)
	var hulls := {}
	for path in paths:
		var variants := FloraScatter.load_model_meshes(path)
		if variants.is_empty():
			get_tree().quit(1)
			return
		for mesh in variants:
			var signature := str(hash(mesh.get_faces()))
			var shape := mesh.create_convex_shape(true, true)
			if shape == null:
				get_tree().quit(1)
				return
			hulls[signature] = shape
	var library := Resource.new()
	library.set_meta("hulls", hulls)
	var result := ResourceSaver.save(library, "res://game/environment/rock_hulls.res")
	print("Saved %d collision hulls. %s" % [hulls.size(), error_string(result)])
	get_tree().quit(0 if result == OK else 1)
