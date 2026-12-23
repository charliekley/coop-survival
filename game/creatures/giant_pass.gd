class_name GiantPass
extends RefCounted
## One walk of the horizon giant: a straight line outside the playable square, as a pure function of the
## world clock. Every peer computes the same position from these four numbers, so nothing is streamed.

## World seconds at which it starts.
var start: float = 0.0
var close: bool = false
## Bearing (radians, atan2(x, z)) from the middle of the map to the nearest point of the line.
var bearing: float = 0.0
## 1 or -1: which way along the line it walks.
var side: int = 1


static func create(p_start: float, p_close: bool, p_bearing: float, p_side: int) -> GiantPass:
	var out := GiantPass.new()
	out.start = p_start
	out.close = p_close
	out.bearing = p_bearing
	out.side = 1 if p_side >= 0 else -1
	return out


func to_dict() -> Dictionary:
	return {"start": start, "close": close, "bearing": bearing, "side": side}


## Null for anything that is not a sane pass (saves and packets are not trusted).
static func from_dict(data: Variant) -> GiantPass:
	if not data is Dictionary:
		return null
	var d: Dictionary = data
	for key: String in ["start", "bearing", "side"]:
		if not (d.get(key) is float or d.get(key) is int) or not is_finite(float(d[key])):
			return null
	return create(float(d["start"]), d.get("close") is bool and bool(d["close"]), wrapf(float(d["bearing"]), -PI, PI), int(d["side"]))


func outward() -> Vector3:
	return Vector3(sin(bearing), 0.0, cos(bearing))


## Walking direction.
func heading() -> Vector3:
	return outward().cross(Vector3.UP) * float(side)


## How far out the line runs. The farthest corner of a square in direction n is half * (|n.x| + |n.z|),
## so adding the clearance keeps the whole line (however long) outside it.
func distance(cfg: HorizonGiantConfig, half: float) -> float:
	var n := outward()
	return half * (absf(n.x) + absf(n.z)) + cfg.pick(cfg.clearance, close)


func position(cfg: HorizonGiantConfig, half: float, elapsed: float) -> Vector3:
	var along := cfg.speed * elapsed - cfg.pick(cfg.length, close) * 0.5
	var p := outward() * distance(cfg, half) + heading() * along
	p.y = cfg.pick(cfg.base_height, close)
	return p


## 0..1: out of the haze, across, and back into it.
func presence(cfg: HorizonGiantConfig, elapsed: float) -> float:
	var left := cfg.duration(close) - elapsed
	return smoothstep(0.0, cfg.fade_s, elapsed) * smoothstep(0.0, cfg.fade_s, left)


## Calls so far at `elapsed` (0 = none yet).
static func calls(cfg: HorizonGiantConfig, elapsed: float) -> int:
	return maxi(0, floori((elapsed - cfg.first_call_s) / maxf(cfg.call_every_s, 1.0)) + 1)


## Footfalls so far (six per walk cycle).
static func steps(cfg: HorizonGiantConfig, elapsed: float) -> int:
	return maxi(0, floori(elapsed * 6.0 / maxf(cfg.gait_s, 0.1)))
