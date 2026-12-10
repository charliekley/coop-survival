@abstract
class_name ContentDef
extends Resource
## Base class for every data-driven content definition (items, recipes, ...).
## Definitions live as .tres files under res://data/<kind>/ and are loaded by the `Content` autoload.
## Cross-references between definitions use string ids (never resource paths), so files stay hand-editable.

## Unique id within its kind, snake_case. Must equal the file name without extension.
@export var id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
## Optional icon (res:// path to a texture). Leave empty for a generated placeholder icon.
@export_file("*.png", "*.svg") var icon_path: String = ""


## Returns a list of human-readable problems (empty when valid). `db` is the Content autoload.
func validate(_db: Object) -> PackedStringArray:
	var errs := PackedStringArray()
	if id.is_empty():
		errs.append("%s has empty id" % resource_path)
	return errs
