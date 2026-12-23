class_name ScanProps
extends RefCounted
## Builds the scannable props at the crash site, the artifact and the aft section, and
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
	{"id": "crashed_fabricator", "key": "crash_fabricator_0", "poi": "crash_site", "off": Vector2(-2, -6)},
	{"id": "tank_fragment", "key": "crash_tank_0", "poi": "crash_site", "off": Vector2(-10, -19)},
	{"id": "tank_fragment", "key": "crash_tank_1", "poi": "crash_site", "off": Vector2(14, -14)},
	{"id": "tank_fragment", "key": "crash_tank_2", "poi": "crash_site", "off": Vector2(-18, 8)},
	{"id": "solar_array_wreck", "key": "crash_solar_0", "poi": "crash_site", "off": Vector2(17, -5)},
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
	# Side-grade patterns: a reason to walk out to the second escape pod.
	{"id": "tool_locker", "key": "lost_pod_locker_0", "poi": "lost_pod", "off": Vector2(5.5, 4.5)},
	# Vehicles (docs/design/VEHICLES.md).
	{"id": "scout_wreck", "key": "aft_scout_0", "poi": "aft_section", "off": Vector2(-4, 12)},
	{"id": "crawler_hulk", "key": "badlands_hulk_0", "poi": "ore_field", "off": Vector2(-17, -13)},
	{"id": "drone_wreck", "key": "badlands_drone_0", "poi": "ore_field", "off": Vector2(-20, 20)},
	{"id": "crawler_hulk", "key": "barrens_hulk_0", "poi": "cave", "off": Vector2(15, 14)},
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
		if entry.poi == "crash_site":
			var approach := world.environment.get_poi("pod") - pos
			prop.rotation.y = atan2(approach.x, approach.z)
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
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	if VehicleWreck.has(scannable_id):
		VehicleWreck.attach(body, scannable_id)
		box.size = VehicleWreck.get_size(scannable_id)
	else:
		var height := SalvageModel.new().attach(body,scannable_id)
		var radius := 1.0 if scannable_id != "alien_artifact" else 0.9
		box.size = Vector3(radius * 2.0, height, radius * 2.0)
	shape.shape = box
	shape.position.y = box.size.y * 0.5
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
