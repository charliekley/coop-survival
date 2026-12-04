class_name BuildMaterialSet
extends Resource
## Shared palette for all building pieces (assets/materials/building/building_materials.tres).

const DEFAULT_PATH: String = "res://assets/materials/building/building_materials.tres"

@export var panel: StandardMaterial3D
@export var trim: StandardMaterial3D
@export var dark: StandardMaterial3D
@export var accent: StandardMaterial3D
@export var glass: StandardMaterial3D


static func load_default() -> BuildMaterialSet:
	var m := load(DEFAULT_PATH) as BuildMaterialSet
	return m if m != null else BuildMaterialSet.new()
