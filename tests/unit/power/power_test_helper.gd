class_name PowerTestHelper
extends RefCounted
## Test helpers: instance machine scenes without BuildService (which another branch implements).


## Instances a machine piece under world.entities, like BuildService will. `id` 0 = allocate (server).
static func spawn(world: World, piece_id: String, pos: Vector3, id: int = 0, state: Dictionary = {}) -> Machine:
	var piece := Content.get_build_piece(piece_id)
	assert(piece != null and piece.scene_path != "", "piece %s has a scene" % piece_id)
	var m := (load(piece.scene_path) as PackedScene).instantiate() as Machine
	var eid := id if id > 0 else world.new_entity_id()
	m.name = "P%d" % eid
	m.set_meta("entity_id", eid)
	m.set_meta("piece_id", piece_id)
	m.position = pos
	world.entities.add_child(m)
	m.on_placed(world, eid)
	if not state.is_empty():
		m.deserialize_entity(state)
	return m


## Same machine on a client world (same name/path so the synchronizer matches).
static func mirror(world: World, piece_id: String, pos: Vector3, id: int) -> Machine:
	return spawn(world, piece_id, pos, id)


## Advance the server simulation by `seconds` in `step` sized ticks.
static func advance(world: World, seconds: float, step: float = 0.5) -> void:
	var t := 0.0
	while t < seconds:
		world.power.tick(step)
		t += step
