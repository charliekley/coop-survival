class_name ScanProps
extends RefCounted
## Builds the scannable props at the crash site, the artifact and the aft section (primitives), and
## makes the exploration landmarks scannable (their own collision bodies get a Scannable).
## Deterministic: every peer builds the same props with the same names and instance keys.

const LAYER_STRUCTURE := 4
const LAYER_INTERACTABLE := 8
const SCAN_INTERACT_DISTANCE := 4.5
const GLYPH_COLOR := Color(0.2, 0.95, 1.0)
## A landmark is scannable when a ScannableDef LANDMARK_PREFIX + <landmark id> exists; that id is also
## its instance key. Landmarks are big, so they are aimed at from the full aim-ray length.
const LANDMARK_PREFIX := "landmark_"
const LANDMARK_INTERACT_DISTANCE := 6.0

## {scannable_id, instance_key, poi, offset (x, z)}. Offsets keep >= 6 m from the pod and 5-25 m
## from the crash site, away from the log pickups.
const LAYOUT: Array[Dictionary] = [
	{"id": "crashed_fabricator", "key": "crash_fabricator_0", "poi": "crash_site", "off": Vector2(-12, -8)},
	{"id": "tank_fragment", "key": "crash_tank_0", "poi": "crash_site", "off": Vector2(-6, -16)},
	{"id": "tank_fragment", "key": "crash_tank_1", "poi": "crash_site", "off": Vector2(14, -14)},
	{"id": "tank_fragment", "key": "crash_tank_2", "poi": "crash_site", "off": Vector2(-18, 8)},
	{"id": "solar_array_wreck", "key": "crash_solar_0", "poi": "crash_site", "off": Vector2(-4, 18)},
	{"id": "extractor_fragment", "key": "crash_extractor_0", "poi": "crash_site", "off": Vector2(20, 10)},
	{"id": "extractor_fragment", "key": "crash_extractor_1", "poi": "crash_site", "off": Vector2(24, -4)},
	{"id": "extractor_fragment", "key": "crash_extractor_2", "poi": "crash_site", "off": Vector2(10, 22)},
	{"id": "alien_artifact", "key": "artifact_0", "poi": "artifact", "off": Vector2(0, 0)},
	{"id": "aft_condenser", "key": "aft_condenser_0", "poi": "aft_section", "off": Vector2(-7, 2)},
	{"id": "aft_condenser", "key": "aft_condenser_1", "poi": "aft_section", "off": Vector2(9, 3)},
	{"id": "survey_drill", "key": "aft_drill_0", "poi": "aft_section", "off": Vector2(1, 6)},
	{"id": "aft_thruster", "key": "aft_thruster_0", "poi": "aft_section", "off": Vector2(13, -3)},
	# Base-building tiers (docs/design/TECH_TREE.md): grove lab, badlands furnace + probe, deep cave.
	{"id": "chem_lab_fragment", "key": "grove_lab_0", "poi": "grove", "off": Vector2(-9, 6)},
	{"id": "chem_lab_fragment", "key": "grove_lab_1", "poi": "grove", "off": Vector2(8, -9)},
	{"id": "arc_furnace_fragment", "key": "badlands_furnace_0", "poi": "ore_field", "off": Vector2(-14, 8)},
	{"id": "arc_furnace_fragment", "key": "badlands_furnace_1", "poi": "ore_field", "off": Vector2(10, 16)},
	{"id": "geothermal_probe", "key": "badlands_probe_0", "poi": "ore_field", "off": Vector2(18, -12)},
	{"id": "assembler_fragment", "key": "cave_assembler_0", "poi": "cave", "off": Vector2(1.5, -1.5)},
	{"id": "assembler_fragment", "key": "cave_assembler_1", "poi": "cave", "off": Vector2(-2, 1)},
]


## Creates the "ScanProps" container under the world and registers every instance with `unlocks`.
static func build_all(world: World, unlocks: UnlockService) -> Node3D:
	var root := Node3D.new()
	root.name = "ScanProps"
	world.add_child(root)
	for entry: Dictionary in LAYOUT:
		var poi := world.environment.get_poi(str(entry["poi"]))
		var off: Vector2 = entry["off"]
		var pos := Vector3(poi.x + off.x, 0.0, poi.z + off.y)
		pos.y = world.get_height(pos.x, pos.z)
		var prop := build_prop(str(entry["id"]), str(entry["key"]))
		prop.position = pos
		prop.rotation.y = float(hash(str(entry["key"])) % 628) * 0.01
		root.add_child(prop)
		unlocks.register_scannable_instance(str(entry["key"]), pos, str(entry["id"]))
	attach_landmarks(world, unlocks)
	DetailCulling.follow_preset(world, [root])
	return root


## Every peer: gives each landmark's collision bodies a Scannable (instance key = scannable id) and
## registers it as a timed scan the server accepts from anywhere within the landmark's clear radius
## plus `scan_reach`. Returns the scannable ids attached.
static func attach_landmarks(world: World, unlocks: UnlockService) -> PackedStringArray:
	var out := PackedStringArray()
	var env := world.environment
	for id: String in env.get_landmarks():
		var scannable_id := LANDMARK_PREFIX + id
		var holder := env.find_child(LandmarkBuilder.HOLDER_PREFIX + id, true, false)
		if Content.get_scannable(scannable_id) == null or holder == null:
			continue
		for body: Node in holder.find_children("*", "StaticBody3D", true, false):
			add_scan_target(body, scannable_id, scannable_id, LANDMARK_INTERACT_DISTANCE)
		var spec := env.get_landmark_spec(id)
		var reach := (spec.clear_radius if spec != null else 0.0) + unlocks.config.scan_reach
		unlocks.register_scannable_instance(scannable_id, env.get_poi(id), scannable_id, reach, true)
		out.append(scannable_id)
	return out


static func build_prop(scannable_id: String, instance_key: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = instance_key
	body.collision_layer = LAYER_STRUCTURE | LAYER_INTERACTABLE
	body.collision_mask = 0
	var height := 1.0
	match scannable_id:
		"crashed_fabricator":
			height = _build_fabricator(body)
		"tank_fragment":
			height = _build_tank(body)
		"solar_array_wreck":
			height = _build_solar(body)
		"extractor_fragment":
			height = _build_extractor(body)
		"alien_artifact":
			height = _build_artifact(body)
		"aft_condenser":
			height = _build_condenser(body)
		"survey_drill":
			height = _build_drill_rig(body)
		"aft_thruster":
			height = _build_thruster(body)
		"chem_lab_fragment":
			height = _build_lab(body)
		"arc_furnace_fragment":
			height = _build_furnace(body)
		"geothermal_probe":
			height = _build_probe(body)
		"assembler_fragment":
			height = _build_assembler(body)
		_:
			_add_box(body, Vector3(1, 1, 1), Vector3(0, 0.5, 0), Color(0.5, 0.5, 0.5))
	var radius := 1.0 if scannable_id != "alien_artifact" else 0.9
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(radius * 2.0, height, radius * 2.0)
	shape.shape = box
	shape.position.y = height * 0.5
	body.add_child(shape)
	add_scan_target(body, scannable_id, instance_key, SCAN_INTERACT_DISTANCE)
	return body


## Adds the Scannable + ScanInteractable pair to a collision body.
static func add_scan_target(body: Node, scannable_id: String, instance_key: String, max_distance: float) -> void:
	var scannable := Scannable.new()
	scannable.name = "Scannable"
	scannable.scannable_id = scannable_id
	scannable.instance_key = instance_key
	body.add_child(scannable)
	var inter := ScanInteractable.new()
	inter.name = "Interactable"
	inter.use_prompt = "Scan"
	inter.max_distance = max_distance
	inter.scannable = scannable
	inter.target_id = scannable_id
	body.add_child(inter)


# --- Placeholder visuals ------------------------------------------------------------------------

static func _mat(color: Color, emissive: bool = false, metallic: float = 0.3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = 0.7
	if emissive:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 2.0
	return m


static func _add_mesh(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color, emissive)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _add_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO, emissive: bool = false) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add_mesh(parent, m, pos, color, rot, emissive)


static func _add_cyl(parent: Node3D, r_top: float, r_bottom: float, h: float, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bottom
	m.height = h
	m.radial_segments = 10
	return _add_mesh(parent, m, pos, color, rot)


## Cracked machine: dark casing, a tilted panel, a dim screen and a dangling cable.
static func _build_fabricator(b: Node3D) -> float:
	var steel := Color(0.35, 0.37, 0.4)
	_add_box(b, Vector3(1.8, 1.4, 1.2), Vector3(0, 0.7, 0), steel, Vector3(0, 0, 0.08))
	_add_box(b, Vector3(1.0, 0.5, 0.1), Vector3(0, 1.0, 0.62), Color(0.1, 0.5, 0.55), Vector3(0, 0, 0), true)
	_add_box(b, Vector3(0.4, 1.0, 0.1), Vector3(0.5, 0.9, -0.62), Color(0.15, 0.15, 0.17), Vector3(0.3, 0, 0))
	_add_cyl(b, 0.05, 0.05, 1.2, Vector3(-0.9, 0.5, 0.3), Color(0.8, 0.45, 0.1), Vector3(0, 0, 1.2))
	return 1.5


static func _build_tank(b: Node3D) -> float:
	var shell := Color(0.55, 0.6, 0.62)
	_add_cyl(b, 0.45, 0.45, 1.5, Vector3(0, 0.5, 0), shell, Vector3(0, 0, 1.35))
	_add_cyl(b, 0.2, 0.45, 0.3, Vector3(0.85, 0.75, 0), shell, Vector3(0, 0, 1.35))
	_add_box(b, Vector3(0.08, 0.4, 0.3), Vector3(-0.2, 0.9, 0), Color(0.2, 0.7, 0.8), Vector3.ZERO, true)
	return 1.1


static func _build_solar(b: Node3D) -> float:
	var frame := Color(0.3, 0.3, 0.33)
	_add_box(b, Vector3(2.2, 0.08, 1.4), Vector3(0, 1.1, 0), Color(0.1, 0.18, 0.4), Vector3(0.5, 0.2, 0.1))
	_add_box(b, Vector3(2.3, 0.1, 0.1), Vector3(0, 1.1, 0), frame, Vector3(0.5, 0.2, 0.1))
	_add_cyl(b, 0.07, 0.07, 1.4, Vector3(-0.9, 0.6, -0.4), frame, Vector3(0.1, 0, 0.1))
	_add_cyl(b, 0.07, 0.07, 1.0, Vector3(0.9, 0.4, 0.1), frame, Vector3(-0.2, 0, -0.3))
	return 1.6


## Drill fragment: a spiral-ish cone on a base block.
static func _build_extractor(b: Node3D) -> float:
	_add_box(b, Vector3(1.0, 0.5, 1.0), Vector3(0, 0.25, 0), Color(0.45, 0.4, 0.3))
	_add_cyl(b, 0.0, 0.35, 1.3, Vector3(0, 0.95, 0), Color(0.7, 0.55, 0.2), Vector3(0, 0, 0.25))
	_add_cyl(b, 0.08, 0.08, 0.6, Vector3(0.5, 0.7, 0.3), Color(0.25, 0.25, 0.28), Vector3(0.4, 0, 0))
	return 1.6


## Life-support condenser: tall tank on a skid with a cracked teal panel.
static func _build_condenser(b: Node3D) -> float:
	_add_box(b, Vector3(1.4, 0.25, 1.1), Vector3(0, 0.12, 0), Color(0.3, 0.3, 0.33))
	_add_cyl(b, 0.45, 0.45, 1.6, Vector3(-0.2, 1.05, 0), Color(0.55, 0.62, 0.72), Vector3(0, 0, 0.12))
	_add_box(b, Vector3(0.45, 0.6, 0.06), Vector3(0.45, 0.8, 0.45), GLYPH_COLOR, Vector3.ZERO, true)
	_add_cyl(b, 0.07, 0.07, 1.1, Vector3(0.45, 0.5, -0.3), Color(0.25, 0.25, 0.28), Vector3(0, 0, 1.2))
	return 1.9


## Manoeuvring thruster: a nozzle cluster on a torn bracket, nozzle glow still warm.
static func _build_thruster(b: Node3D) -> float:
	_add_box(b, Vector3(1.0, 0.5, 0.8), Vector3(0, 0.25, 0), Color(0.3, 0.3, 0.33), Vector3(0, 0, 0.15))
	for i: int in 3:
		var z := -0.3 + 0.3 * float(i)
		_add_cyl(b, 0.08, 0.2, 0.5, Vector3(0.55, 0.45, z), Color(0.5, 0.48, 0.5), Vector3(0, 0, -PI * 0.5))
	_add_box(b, Vector3(0.05, 0.3, 0.7), Vector3(0.8, 0.45, 0), Color(1.0, 0.45, 0.2), Vector3.ZERO, true)
	return 1.0


## Survey drill rig: tripod frame over a long bit.
static func _build_drill_rig(b: Node3D) -> float:
	var frame := Color(0.85, 0.6, 0.2)
	for i: int in 3:
		var a := TAU * float(i) / 3.0
		var leg := _add_box(b, Vector3(0.12, 2.4, 0.12), Vector3(cos(a) * 0.55, 1.1, sin(a) * 0.55), frame)
		leg.rotation = Vector3(sin(a) * 0.25, 0, -cos(a) * 0.25)
	_add_box(b, Vector3(0.6, 0.4, 0.6), Vector3(0, 2.2, 0), Color(0.3, 0.3, 0.33))
	_add_cyl(b, 0.02, 0.12, 1.8, Vector3(0, 1.0, 0), Color(0.62, 0.66, 0.7), Vector3(0, 0, 0.05))
	return 2.4


## Dark faceted obelisk with emissive glyph strips.
static func _build_artifact(b: Node3D) -> float:
	var stone := Color(0.07, 0.08, 0.1)
	var pillar := _add_cyl(b, 0.45, 0.9, 4.0, Vector3(0, 2.0, 0), stone)
	(pillar.mesh as CylinderMesh).radial_segments = 5
	var tip := _add_cyl(b, 0.0, 0.45, 0.8, Vector3(0, 4.4, 0), stone)
	(tip.mesh as CylinderMesh).radial_segments = 5
	for i: int in 5:
		var a := TAU * float(i) / 5.0
		var strip := _add_box(b, Vector3(0.08, 2.4, 0.04), Vector3(cos(a) * 0.58, 2.0, sin(a) * 0.58), GLYPH_COLOR, Vector3(0, -a + PI * 0.5, 0.08), true)
		strip.rotation.y = -a + PI * 0.5
	return 4.8


## Fungus-grown lab module: a glass-fronted cabinet half swallowed by caps.
static func _build_lab(b: Node3D) -> float:
	_add_box(b, Vector3(1.4, 1.1, 0.8), Vector3(0, 0.55, 0), Color(0.75, 0.76, 0.72), Vector3(0, 0, -0.1))
	_add_box(b, Vector3(0.9, 0.5, 0.05), Vector3(0, 0.75, 0.42), Color(0.3, 0.8, 0.75), Vector3.ZERO, true)
	_add_cyl(b, 0.55, 0.1, 0.25, Vector3(-0.5, 1.2, 0.1), Color(0.55, 0.35, 0.6))
	_add_cyl(b, 0.06, 0.08, 0.7, Vector3(-0.5, 0.8, 0.1), Color(0.8, 0.75, 0.7))
	return 1.4


## Cracked arc furnace: a squat crucible with its electrode mast bent over, still glowing inside.
static func _build_furnace(b: Node3D) -> float:
	_add_cyl(b, 0.7, 0.8, 1.0, Vector3(0, 0.5, 0), Color(0.3, 0.3, 0.33))
	_add_cyl(b, 0.45, 0.45, 0.06, Vector3(0, 1.02, 0), Color(1.0, 0.45, 0.15), Vector3.ZERO)
	_add_box(b, Vector3(0.15, 1.6, 0.15), Vector3(0.6, 1.3, 0), Color(0.85, 0.55, 0.15), Vector3(0, 0, 0.6))
	return 1.6


## Vent survey probe: a spike on a tripod with a blinking head.
static func _build_probe(b: Node3D) -> float:
	for i: int in 3:
		var a := TAU * float(i) / 3.0
		_add_box(b, Vector3(0.06, 1.0, 0.06), Vector3(cos(a) * 0.3, 0.45, sin(a) * 0.3), Color(0.85, 0.6, 0.2), Vector3(sin(a) * 0.3, 0, -cos(a) * 0.3))
	_add_cyl(b, 0.12, 0.12, 0.3, Vector3(0, 1.0, 0), Color(0.3, 0.3, 0.33))
	_add_box(b, Vector3(0.1, 0.1, 0.1), Vector3(0, 1.2, 0), Color(1.0, 0.4, 0.2), Vector3.ZERO, true)
	return 1.3


## Assembler core off a cargo pallet: a gantry block with a robot arm folded across it.
static func _build_assembler(b: Node3D) -> float:
	_add_box(b, Vector3(1.4, 0.15, 1.0), Vector3(0, 0.08, 0), Color(0.45, 0.35, 0.2))
	_add_box(b, Vector3(1.0, 0.7, 0.8), Vector3(0, 0.5, 0), Color(0.82, 0.83, 0.8), Vector3(0, 0.2, 0))
	_add_box(b, Vector3(0.12, 0.12, 0.9), Vector3(0.2, 1.0, 0), Color(0.95, 0.5, 0.1), Vector3(0.5, 0, 0))
	_add_box(b, Vector3(0.3, 0.2, 0.05), Vector3(-0.2, 0.6, 0.42), Color(1.0, 0.75, 0.35), Vector3.ZERO, true)
	return 1.2
