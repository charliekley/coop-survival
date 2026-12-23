class_name ScanController
extends Node
## Local-player scanner logic (child of the local Player). While the held item is a scanner and the
## primary button is down over a not-yet-scanned Scannable, progress accumulates over
## ScannableDef.scan_time. It calls `UnlockService.request_scan_begin` when a scan starts (the server
## times landmark scans from it) and `request_scan` on completion.
## Progress is reported via `UnlockService.scan_progress(scannable_id, fraction)` (-1 = idle).
## Testable without input: call `advance(delta, pressing)` or `step(delta, pressing, target)`.

var player: Player
var world: World
## Seconds scanned on the current target.
var progress_s: float = 0.0
var _lost_time := 0.0
var _current_key: String = ""
var _active: bool = false
## instance_key -> seconds until it may be re-sent (waiting for the server's answer)
var _pending: Dictionary = {}
var _config: CraftingConfig = CraftingConfig.load_default()


func setup(p_player: Player, p_world: World) -> void:
	player = p_player
	world = p_world


func _process(delta: float) -> void:
	if player == null or world == null:
		return
	advance(delta, Input.is_action_pressed("primary") and not player.is_input_blocked())


## One frame using the player's real aim target and held item.
func advance(delta: float, pressing: bool) -> void:
	step(delta, pressing and is_holding_scanner(), _find_target() if pressing else null)


func is_holding_scanner() -> bool:
	var def := Content.get_item(player.held_item_id)
	return def != null and def.tool_kind == "scanner"


## A longsight scanner forgives nothing: losing the target restarts the scan.
func _needs_steady_aim() -> bool:
	var def := Content.get_item(player.held_item_id) if player != null and Content.has_item(player.held_item_id) else null
	return def != null and def.get_stat(UnlockService.STAT_SCAN_STEADY) > 0.0


func _find_target() -> Scannable:
	if not is_holding_scanner():
		return null
	var aim := player.get_aim_target()
	if aim == null:
		# Nothing within reach: perhaps the giant on the horizon, which has no body to aim at.
		return world.creatures.giant.subject_for(player) if world.creatures != null else null
	return Scannable.find_for(aim.get_parent())


## One frame against an explicit target (null = nothing scannable aimed at).
func step(delta: float, pressing: bool, target: Scannable) -> void:
	for k: String in _pending.keys():
		_pending[k] = float(_pending[k]) - delta
		if float(_pending[k]) <= 0.0:
			_pending.erase(k)
	if pressing and target == null and _active:
		_lost_time += delta
		if _lost_time <= _config.scan_grace_seconds and not _needs_steady_aim():
			return
	_lost_time = 0.0
	var def: ScannableDef = Content.get_scannable(target.scannable_id) if target else null
	var key := world.local_player_key()
	if not pressing or def == null or _pending.has(target.instance_key) \
			or world.unlocks.has_scanned_instance(key, target.scannable_id if target.scannable_id.begins_with("bio_") else target.instance_key):
		_reset()
		return
	if target.instance_key != _current_key:
		progress_s = 0.0
		_current_key = target.instance_key
		world.unlocks.request_scan_begin(def.id, target.instance_key)
	_active = true
	progress_s += delta
	var fraction := clampf(progress_s / maxf(world.unlocks.scan_seconds(key,def), 0.01), 0.0, 1.0)
	world.unlocks.scan_progress.emit(def.id, fraction)
	if fraction >= 1.0:
		_pending[target.instance_key] = _config.scan_pending_timeout
		world.unlocks.request_scan(def.id, target.instance_key)
		_reset()


func _reset() -> void:
	progress_s = 0.0
	_current_key = ""
	if _active:
		_active = false
		world.unlocks.scan_progress.emit("", -1.0)
