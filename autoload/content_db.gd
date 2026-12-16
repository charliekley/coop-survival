extends Node
## `Content` autoload: read-only registry of every data definition under res://data/.
## Global on purpose: content is immutable at runtime and identical for every session.
## Add content by dropping a .tres into the right folder; no code changes needed.

const DIRS: Dictionary = {
	"items": "res://data/items",
	"recipes": "res://data/recipes",
	"blueprints": "res://data/blueprints",
	"scannables": "res://data/scannables",
	"build_pieces": "res://data/build_pieces",
	"machines": "res://data/machines",
	"creatures": "res://data/creatures",
	"logs": "res://data/logs",
	"resource_nodes": "res://data/resource_nodes",
}

var items: Dictionary = {}           # String -> ItemDef
var recipes: Dictionary = {}         # String -> RecipeDef
var blueprints: Dictionary = {}      # String -> BlueprintDef
var scannables: Dictionary = {}      # String -> ScannableDef
var build_pieces: Dictionary = {}    # String -> BuildPieceDef
var machines: Dictionary = {}        # String -> MachineDef
var creatures: Dictionary = {}       # String -> CreatureDef
var logs: Dictionary = {}            # String -> DataLogDef
var resource_nodes: Dictionary = {}  # String -> ResourceNodeDef

var core_config: CoreConfig


func _ready() -> void:
	reload()


func reload() -> void:
	for kind: String in DIRS:
		var table: Dictionary = get(kind)
		table.clear()
		_load_dir(DIRS[kind], table)
	core_config = load("res://data/config/core.tres") as CoreConfig
	if core_config == null:
		core_config = CoreConfig.new()


func _load_dir(dir: String, into: Dictionary) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for file: String in ResourceLoader.list_directory(dir):
		if file.ends_with("/"):
			_load_dir(dir.path_join(file.trim_suffix("/")), into)
			continue
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var res := load(dir.path_join(file)) as ContentDef
		if res == null:
			push_error("Content: %s is not a ContentDef" % dir.path_join(file))
			continue
		if res.id.is_empty():
			res.id = file.get_basename()
		if into.has(res.id):
			push_error("Content: duplicate id '%s' in %s" % [res.id, dir])
		into[res.id] = res


## Validates every definition's cross-references. Returns a list of problems (empty = OK).
func validate_all() -> PackedStringArray:
	var errs := PackedStringArray()
	for kind: String in DIRS:
		var table: Dictionary = get(kind)
		for id: String in table:
			var def: ContentDef = table[id]
			errs.append_array(def.validate(self))
			if def.resource_path != "" and def.resource_path.get_file().get_basename() != id:
				errs.append("%s: id '%s' does not match file name" % [def.resource_path, id])
	return errs


func get_item(id: String) -> ItemDef: return items.get(id)
func get_recipe(id: String) -> RecipeDef: return recipes.get(id)
func get_blueprint(id: String) -> BlueprintDef: return blueprints.get(id)
func get_scannable(id: String) -> ScannableDef: return scannables.get(id)
func get_build_piece(id: String) -> BuildPieceDef: return build_pieces.get(id)
func get_machine(id: String) -> MachineDef: return machines.get(id)
func get_creature(id: String) -> CreatureDef: return creatures.get(id)
func get_log(id: String) -> DataLogDef: return logs.get(id)
func get_resource_node(id: String) -> ResourceNodeDef: return resource_nodes.get(id)

func has_item(id: String) -> bool: return items.has(id)
func has_recipe(id: String) -> bool: return recipes.has(id)
func has_blueprint(id: String) -> bool: return blueprints.has(id)
func has_build_piece(id: String) -> bool: return build_pieces.has(id)
func has_machine(id: String) -> bool: return machines.has(id)
func has_log(id: String) -> bool: return logs.has(id)


## Recipes for a given station id ("hand", "fabricator", "smelter"...), sorted by id.
func recipes_for_station(station: String) -> Array[RecipeDef]:
	var out: Array[RecipeDef] = []
	for id: String in recipes:
		var r: RecipeDef = recipes[id]
		if r.station == station:
			out.append(r)
	out.sort_custom(func(a: RecipeDef, b: RecipeDef) -> bool: return a.id < b.id)
	return out


func item_name(id: String) -> String:
	var d := get_item(id)
	return d.display_name if d and d.display_name != "" else id
