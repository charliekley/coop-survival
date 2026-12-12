class_name GroundWear
extends Node
## Emergent worn trails: a low-res wear map (0..1 per cell) over the whole world that grows, very slowly,
## where players actually walk on the ground. Host-authoritative; clients hold a read-only mirror of the
## quantized levels (0..255) that the terrain shader draws and flora/grass can read via
## `GameEnvironment.get_wear(x, z)`.
## OWNER: agent F (world/environment). Lives under TimeService (which forwards save/join hooks), so
## world.tscn stays untouched: `world.time_service.wear`.
##
## Server: samples every player's position each `sample_interval_s`; grounded movement adds wear along the
## path (bilinear splat, saturating, more for sprinting). Changed levels go to clients as sparse updates
## every `broadcast_interval_s`; joiners get the whole map compressed in on_peer_ready. Saved as base64 of
## the zstd-compressed 16-bit wear image. Everyone: the GPU texture is re-uploaded at most once per
## `gpu_upload_interval_s`, and only when something changed.

## Everyone: some cells' visible level changed (world-space rect of the batch). Flora/grass can thin out.
signal wear_changed(area: Rect2)

const DEFAULT_CONFIG_PATH: String = "res://game/environment/ground_wear_config.tres"
const SAVE_VERSION: int = 1
const LEVEL_MAX: int = 255
const WEAR_U16_MAX: int = 65535
const SECONDS_PER_HOUR: float = 3600.0
const COMPRESSION: int = FileAccess.COMPRESSION_ZSTD

@export var config: GroundWearConfig

var world: World
## Cells per side and the world-space corner of cell (0, 0).
var size: int = 0
var origin: Vector2 = Vector2.ZERO
## Off in tests that want to drive sampling by hand (server_sample).
var auto_sample: bool = true

## Server: exact wear 0..1.
var _wear: PackedFloat32Array = PackedFloat32Array()
## Everyone: quantized wear 0..255 (what clients see and the GPU draws).
var _levels: PackedByteArray = PackedByteArray()
## Server: cells with wear > 0 (decay only walks these). idx -> true.
var _active: Dictionary = {}
## Server: cells whose level changed since the last broadcast. idx -> true.
var _dirty: Dictionary = {}
## Server: player_key -> last sampled position.
var _last_pos: Dictionary = {}
var _sample_accum: float = 0.0
var _broadcast_accum: float = 0.0
var _decay_accum: float = 0.0
var _upload_accum: float = 0.0
var _gpu_dirty: bool = false
var _image: Image
var _texture: ImageTexture


func _ensure_config() -> void:
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as GroundWearConfig
	if config == null:
		config = GroundWearConfig.new()


## Everyone, once the world is configured: allocate the map and hook it up to the environment.
func setup(p_world: World) -> void:
	_ensure_config()
	world = p_world
	var env := world.environment
	var extent := env.get_world_size() if env != null else 0.0
	size = maxi(1, int(ceil(extent / config.cell_size)))
	origin = Vector2.ONE * -extent * 0.5
	_wear = PackedFloat32Array()
	_wear.resize(size * size)
	_levels = PackedByteArray()
	_levels.resize(size * size)
	_active.clear()
	_dirty.clear()
	_last_pos.clear()
	if env != null:
		env.attach_wear(self)
		if world.wants_visuals():
			_image = Image.create_from_data(size, size, false, Image.FORMAT_R8, _levels)
			_texture = ImageTexture.create_from_image(_image)
			env.set_wear_texture(_texture, origin, size * config.cell_size)


func is_ready() -> bool:
	return size > 0 and _levels.size() == size * size


## Visible wear 0..1 at world x/z (bilinear over the quantized levels; every peer agrees).
func get_wear(x: float, z: float) -> float:
	if not is_ready():
		return 0.0
	var fx := clampf((x - origin.x) / config.cell_size - 0.5, 0.0, size - 1.001)
	var fz := clampf((z - origin.y) / config.cell_size - 0.5, 0.0, size - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(_levels[j * size + i], _levels[j * size + i + 1], tx)
	var b := lerpf(_levels[(j + 1) * size + i], _levels[(j + 1) * size + i + 1], tx)
	return lerpf(a, b, tz) / LEVEL_MAX


## Server: exact (unquantized) wear of the cell containing x/z.
func get_cell_wear(x: float, z: float) -> float:
	var idx := _cell_index(x, z)
	return _wear[idx] if idx >= 0 and _wear.size() > idx else 0.0


## Number of cells with any wear (server) - for tests and debugging.
func active_cell_count() -> int:
	return _active.size()


func get_texture() -> ImageTexture:
	return _texture


func _cell_index(x: float, z: float) -> int:
	if not is_ready():
		return -1
	var i := int(floor((x - origin.x) / config.cell_size))
	var j := int(floor((z - origin.y) / config.cell_size))
	if i < 0 or j < 0 or i >= size or j >= size:
		return -1
	return j * size + i


# --- Server: accumulation -----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not is_ready() or world == null or not world.is_configured():
		return
	if world.is_server():
		if auto_sample:
			_sample_accum += delta
			if _sample_accum >= config.sample_interval_s:
				server_sample(_sample_accum)
				_sample_accum = 0.0
		_decay_accum += delta
		if _decay_accum >= config.decay_interval_s:
			_server_decay(_decay_accum)
			_decay_accum = 0.0
		_broadcast_accum += delta
		if _broadcast_accum >= config.broadcast_interval_s:
			_broadcast_accum = 0.0
			_server_broadcast()
	if _gpu_dirty:
		_upload_accum += delta
		if _upload_accum >= config.gpu_upload_interval_s:
			_upload_gpu()


## Server: one position sample of every player, `dt` seconds after the previous one. Grounded movement at
## walking speed or faster wears the ground along the way.
func server_sample(dt: float) -> void:
	if world == null or not world.is_server() or world.players == null or dt <= 0.0:
		return
	var env := world.environment
	var seen: Dictionary = {}
	for p: Player in world.players.get_all_players():
		var key := p.player_key
		seen[key] = true
		var pos := p.global_position
		var last: Variant = _last_pos.get(key)
		_last_pos[key] = pos
		if last == null:
			continue
		if world.survival != null and world.survival.is_dead(key):
			continue
		if pos.y - env.get_height(pos.x, pos.z) > config.ground_tolerance:
			continue
		var from := last as Vector3
		var dist := Vector2(pos.x - from.x, pos.z - from.z).length()
		var speed := dist / dt
		if speed < config.min_speed or speed > config.max_speed:
			continue
		server_walk(from, pos, speed >= config.sprint_speed)
	for key: String in _last_pos.keys():
		if not seen.has(key):
			_last_pos.erase(key)


## Server: someone walked on the ground from `a` to `b` (world positions; y ignored).
func server_walk(a: Vector3, b: Vector3, sprinting: bool) -> void:
	if not is_ready():
		return
	var d := Vector2(b.x - a.x, b.z - a.z)
	var length := d.length()
	if length <= 0.0:
		return
	var steps := maxi(1, int(ceil(length / (config.cell_size * 0.5))))
	var amount := config.wear_per_meter * (length / steps) * (config.sprint_mult if sprinting else 1.0)
	for s in steps:
		var t := (s + 0.5) / steps
		_deposit(a.x + d.x * t, a.z + d.y * t, amount)


## Bilinear splat of `amount` around x/z into the four nearest cells (saturating towards 1).
func _deposit(x: float, z: float, amount: float) -> void:
	var fx := (x - origin.x) / config.cell_size - 0.5
	var fz := (z - origin.y) / config.cell_size - 0.5
	var i := int(floor(fx))
	var j := int(floor(fz))
	var tx := fx - i
	var tz := fz - j
	_add(i, j, amount * (1.0 - tx) * (1.0 - tz))
	_add(i + 1, j, amount * tx * (1.0 - tz))
	_add(i, j + 1, amount * (1.0 - tx) * tz)
	_add(i + 1, j + 1, amount * tx * tz)


func _add(i: int, j: int, amount: float) -> void:
	if i < 0 or j < 0 or i >= size or j >= size or amount <= 0.0:
		return
	var idx := j * size + i
	var w := _wear[idx]
	_set_wear(idx, w + amount * (1.0 - w))


func _set_wear(idx: int, w: float) -> void:
	w = clampf(w, 0.0, 1.0)
	_wear[idx] = w
	if w > 0.0:
		_active[idx] = true
	else:
		_active.erase(idx)
	var level := roundi(w * LEVEL_MAX)
	if level != _levels[idx]:
		_levels[idx] = level
		_dirty[idx] = true
		_gpu_dirty = true


func _server_decay(seconds: float) -> void:
	var loss := config.decay_per_hour * seconds / SECONDS_PER_HOUR
	if loss <= 0.0:
		return
	for idx: int in _active.keys():
		_set_wear(idx, _wear[idx] - loss)


## Server: send the cells whose level changed (sparse, capped) to every client; also tells local readers.
func _server_broadcast() -> void:
	if _dirty.is_empty():
		return
	var idx := PackedInt32Array()
	var vals := PackedByteArray()
	for k: int in _dirty.keys():
		if idx.size() >= config.max_cells_per_update:
			break
		idx.append(k)
		vals.append(_levels[k])
	for k: int in idx:
		_dirty.erase(k)
	_rpc_cells.rpc(idx, vals)
	wear_changed.emit(_area_of(idx))


## Server: push pending changes out now (tests, tools) and upload the texture.
func flush_now() -> void:
	while not _dirty.is_empty():
		_server_broadcast()
	_upload_gpu()


# --- Replication ------------------------------------------------------------------------------------

## Server: the whole map, compressed, for a joining peer.
func send_snapshot(peer_id: int) -> void:
	if not is_ready():
		return
	_rpc_snapshot.rpc_id(peer_id, size, _levels.compress(COMPRESSION))


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(cells_per_side: int, packed: PackedByteArray) -> void:
	if cells_per_side != size:
		push_warning("GroundWear: snapshot of %d cells per side, expected %d" % [cells_per_side, size])
		return
	var raw := packed.decompress(size * size, COMPRESSION)
	if raw.size() != size * size:
		return
	_levels = raw
	_gpu_dirty = true
	_upload_gpu()
	wear_changed.emit(Rect2(origin, Vector2.ONE * size * config.cell_size))


@rpc("authority", "call_remote", "reliable")
func _rpc_cells(idx: PackedInt32Array, vals: PackedByteArray) -> void:
	if not is_ready() or idx.size() != vals.size():
		return
	var n := _levels.size()
	for k in idx.size():
		if idx[k] >= 0 and idx[k] < n:
			_levels[idx[k]] = vals[k]
	_gpu_dirty = true
	wear_changed.emit(_area_of(idx))


func _area_of(idx: PackedInt32Array) -> Rect2:
	if idx.is_empty():
		return Rect2()
	var lo := Vector2i(size, size)
	var hi := Vector2i(-1, -1)
	for k: int in idx:
		var c := Vector2i(k % size, k / size)
		lo = lo.min(c)
		hi = hi.max(c)
	return Rect2(origin + Vector2(lo) * config.cell_size, Vector2(hi - lo + Vector2i.ONE) * config.cell_size)


func _upload_gpu() -> void:
	_upload_accum = 0.0
	_gpu_dirty = false
	if _texture == null:
		return
	_image.set_data(size, size, false, Image.FORMAT_R8, _levels)
	_texture.update(_image)


# --- Save ---------------------------------------------------------------------------------------------

## JSON-safe: the 16-bit wear image, zstd-compressed, base64.
func serialize() -> Dictionary:
	if not is_ready():
		return {}
	var raw := PackedByteArray()
	raw.resize(size * size * 2)
	for idx: int in _active.keys():
		raw.encode_u16(idx * 2, roundi(_wear[idx] * WEAR_U16_MAX))
	return {"version": SAVE_VERSION, "cell_size": config.cell_size, "size": size,
		"data": Marshalls.raw_to_base64(raw.compress(COMPRESSION))}


## Server, after setup. A map saved with another grid (config changed) is dropped: trails regrow.
func deserialize(data: Dictionary) -> void:
	if not is_ready() or data.is_empty():
		return
	if int(data.get("size", 0)) != size or not is_equal_approx(float(data.get("cell_size", 0.0)), config.cell_size):
		push_warning("GroundWear: saved wear map has another grid; starting fresh")
		return
	var raw := Marshalls.base64_to_raw(str(data.get("data", ""))).decompress(size * size * 2, COMPRESSION)
	if raw.size() != size * size * 2:
		push_warning("GroundWear: saved wear map is damaged; starting fresh")
		return
	for idx in size * size:
		var v := raw.decode_u16(idx * 2)
		if v > 0:
			_set_wear(idx, float(v) / WEAR_U16_MAX)
	_dirty.clear()
	_upload_gpu()
