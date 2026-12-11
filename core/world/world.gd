class_name World
extends Node3D
## Root of one game world (one per Session). Holds the environment, the gameplay services and the
## entity containers. Find it from any node with `World.of(self)`.
##
## Lifecycle:
##   server: Session creates World -> start_as_server() -> configure(info) -> SaveService loads ->
##           services.deserialize() -> players join (notify_peer_ready).
##   client: Session creates World before connecting -> host welcomes -> configure(info).

signal configured
## LOCAL ONLY: gameplay code asks the local UI to open a screen. The UI (ui/) listens.
## kind / data:  "container" {"inventory_id", "title"} · "machine" {"entity_id"} ·
##   "crafting" {"station", "entity_id"} · "log" {"log_id"} · "build_menu" {} · "message" {"text"}
signal ui_requested(kind: String, data: Dictionary)

## Services in hook order. Order matters: deserialization and peer_ready snapshots run in this order.
@onready var time_service: TimeService = $Services/TimeService
@onready var unlocks: UnlockService = $Services/UnlockService
@onready var inventory: InventoryService = $Services/InventoryService
@onready var gathering: GatherService = $Services/GatherService
@onready var building: BuildService = $Services/BuildService
@onready var power: PowerService = $Services/PowerService
@onready var crafting: CraftingService = $Services/CraftingService
@onready var creatures: CreatureService = $Services/CreatureService
@onready var story: StoryService = $Services/StoryService
@onready var survival: SurvivalService = $Services/SurvivalService
@onready var players: PlayerService = $Services/PlayerService
@onready var save_service: SaveService = $Services/SaveService
@onready var environment: GameEnvironment = $Environment
@onready var entities: Node3D = $Entities

var session: Session
## {"world_name": String, "seed": int, "created_unix": int, ...}. Same on host and clients.
var info: Dictionary = {}

var _configured: bool = false
var _next_entity_id: int = 1
var _air_providers: Array[Callable] = []
var _shelter_providers: Array[Callable] = []
var _light_providers: Array[Callable] = []
var _audio: WorldAudio


static func of(node: Node) -> World:
	var n := node
	while n != null:
		if n is World:
			return n
		n = n.get_parent()
	return null


func _enter_tree() -> void:
	for s: Node in $Services.get_children():
		if s is WorldService:
			(s as WorldService).world = self


func _ready() -> void:
	# Local gameplay sounds (no-op headless). Built in code so world.tscn stays untouched.
	var audio := WorldAudio.new()
	audio.name = "WorldAudio"
	add_child(audio)
	_audio = audio


## Local sound glue (see WorldAudio). Null until _ready.
func get_audio() -> WorldAudio:
	return _audio


func get_services() -> Array[WorldService]:
	var out: Array[WorldService] = []
	for s: Node in $Services.get_children():
		if s is WorldService:
			out.append(s)
	return out


## False on headless runs and in sessions that opted out of visuals (tests): skip meshes, cameras, sky.
func wants_visuals() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return session == null or session.visuals_enabled


func is_server() -> bool:
	return session != null and session.is_server()


func is_configured() -> bool:
	return _configured


## Server: decide world info (new world or from save), configure, load state.
func start_as_server(options: Dictionary) -> Error:
	var world_name := str(options.get("world_name", "world"))
	save_service.setup(session.save_root, world_name)
	var data: Dictionary = {}
	if not bool(options.get("new", false)) and save_service.save_exists():
		data = save_service.read_save()
		if data.is_empty():
			push_error("World: save for '%s' could not be read" % world_name)
			return ERR_FILE_CORRUPT
	if data.is_empty():
		var seed_value := int(options.get("seed", randi()))
		configure({"world_name": world_name, "seed": seed_value, "created_unix": int(Time.get_unix_time_from_system()),
			"difficulty": str(options.get("difficulty", "normal"))})
	else:
		var w: Dictionary = data.get("world", {})
		_next_entity_id = int(w.get("next_entity_id", 1))
		configure(w.get("info", {}))
		save_service.apply_loaded(data)
	return OK


## Everyone: apply world info and let services build seed-dependent content.
func configure(p_info: Dictionary) -> void:
	info = p_info
	info["seed"] = int(info.get("seed", 0))
	# New worlds get the current terrain generator; saves keep theirs (migrated v1 saves: legacy terrain).
	info["terrain_version"] = int(info.get("terrain_version", GameEnvironment.TERRAIN_VERSION))
	environment.build(int(info["seed"]), int(info["terrain_version"]))
	_configured = true
	for s: WorldService in get_services():
		s.on_world_configured()
	configured.emit()


## Server: called by Session when a player has joined (and for the host's own player).
func notify_peer_ready(p: PlayerInfo) -> void:
	for s: WorldService in get_services():
		s.on_peer_ready(p)


func notify_peer_left(p: PlayerInfo) -> void:
	for s: WorldService in get_services():
		s.on_peer_left(p)


# --- Entities --------------------------------------------------------------------------------------

## Server: allocate a unique, persistent id for a new entity (structure, machine, creature...).
func new_entity_id() -> int:
	var id := _next_entity_id
	_next_entity_id += 1
	return id


func get_next_entity_id() -> int:
	return _next_entity_id


## Creates (on host AND clients, in the same order) a container Node3D under Entities plus a
## MultiplayerSpawner that replicates its children using `spawn_function(data) -> Node`.
## Call from a service's _ready(). Spawn on the server with `container.get_meta("spawner").spawn(data)`.
func make_entity_container(container_name: String, spawn_function: Callable) -> Node3D:
	var container := Node3D.new()
	container.name = container_name
	$Entities.add_child(container)
	var spawner := MultiplayerSpawner.new()
	spawner.name = container_name + "Spawner"
	$Entities.add_child(spawner)
	spawner.spawn_path = spawner.get_path_to(container)
	spawner.spawn_function = spawn_function
	container.set_meta("spawner", spawner)
	return container


# --- Environment queries ---------------------------------------------------------------------------

func get_height(x: float, z: float) -> float:
	return environment.get_height(x, z)


## Register `func(pos: Vector3) -> bool` that returns true where air is breathable.
func register_air_provider(provider: Callable) -> void:
	_air_providers.append(provider)


func is_breathable(pos: Vector3) -> bool:
	for p: Callable in _air_providers:
		if p.is_valid() and bool(p.call(pos)):
			return true
	return false


## Register `func(pos: Vector3) -> bool` that returns true where a player is sheltered (indoors).
func register_shelter_provider(provider: Callable) -> void:
	_shelter_providers.append(provider)


func is_sheltered(pos: Vector3) -> bool:
	for p: Callable in _shelter_providers:
		if p.is_valid() and bool(p.call(pos)):
			return true
	return false


## Light providers: `func(pos: Vector3) -> bool`, true where a lamp lights the ground. Night predators
## won't enter or attack in lit areas (see is_safe_from_creatures).
func register_light_provider(provider: Callable) -> void:
	_light_providers.append(provider)


func is_lit(pos: Vector3) -> bool:
	for p: Callable in _light_providers:
		if p.is_valid() and bool(p.call(pos)):
			return true
	return false


## Sheltered (inside a base) or lit by a lamp: creatures that avoid shelter stay out and won't attack.
func is_safe_from_creatures(pos: Vector3) -> bool:
	return is_sheltered(pos) or is_lit(pos)


# --- Local helpers (client side) -------------------------------------------------------------------

## Ask the local UI to open a screen (see `ui_requested`). Call only from local-client code.
func request_ui(kind: String, data: Dictionary = {}) -> void:
	ui_requested.emit(kind, data)


func local_player_key() -> String:
	return session.local_player_key() if session else ""


func get_local_player() -> Player:
	return players.get_local_player()
