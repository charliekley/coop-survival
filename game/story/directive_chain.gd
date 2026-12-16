class_name DirectiveChain
extends RefCounted
## Loads the escape pod's directive chain: every DirectiveDef in `data/directives/`, sorted by `order`.
## Read-only data, same on every peer. (Not in the Content registry: that autoload is lead-owned.)

const DEFAULT_DIR := "res://data/directives"


static func load_dir(dir: String = DEFAULT_DIR) -> Array[DirectiveDef]:
	var out: Array[DirectiveDef] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for file: String in ResourceLoader.list_directory(dir):
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var def := load(dir.path_join(file)) as DirectiveDef
		if def == null:
			push_error("DirectiveChain: %s is not a DirectiveDef" % dir.path_join(file))
			continue
		if def.id == "":
			def.id = file.get_basename()
		out.append(def)
	out.sort_custom(func(a: DirectiveDef, b: DirectiveDef) -> bool:
		return a.order < b.order if a.order != b.order else a.id < b.id)
	return out


## Problems with the chain data (empty = OK): each def's own checks, duplicate ids/orders, file names.
static func validate(chain: Array[DirectiveDef]) -> PackedStringArray:
	var errs := PackedStringArray()
	var ids: Dictionary = {}
	var orders: Dictionary = {}
	for def: DirectiveDef in chain:
		errs.append_array(def.validate(Content))
		if ids.has(def.id):
			errs.append("directive id '%s' appears twice" % def.id)
		ids[def.id] = true
		if orders.has(def.order):
			errs.append("directive order %d appears twice (%s)" % [def.order, def.id])
		orders[def.order] = true
		if def.resource_path != "" and def.resource_path.get_file().get_basename() != def.id:
			errs.append("%s: id '%s' does not match file name" % [def.resource_path, def.id])
	return errs
