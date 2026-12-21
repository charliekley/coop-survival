class_name SurvivalModel
extends RefCounted
## Pure stat math (no nodes, no networking) so it can be unit tested.
## A stats dictionary holds {health, oxygen, hunger, thirst, dead, cause} and optionally
## well_fed (seconds left of halved hunger/thirst drain, from cooked meals) and heat_guard (seconds left
## of a thermal tonic's heat resistance).

## Stats key / consume effect: seconds of thermal-tonic heat resistance left.
const HEAT_GUARD := "heat_guard"


static func new_stats(cfg: SurvivalConfig, max_oxygen: float) -> Dictionary:
	return {
		"health": cfg.max_health, "oxygen": max_oxygen, "hunger": cfg.max_hunger,
		"thirst": cfg.max_thirst, "dead": false, "cause": "",
	}


## Advance `s` by `delta` seconds. Returns true if health reached 0 (caller handles death).
static func step(s: Dictionary, delta: float, breathable: bool, max_oxygen: float, cfg: SurvivalConfig,
		o2_drain_mult: float = 1.0, needs_drain_mult: float = 1.0, filtering: bool = false,
		refill_mult: float = 1.0) -> bool:
	if bool(s["dead"]) or delta <= 0.0:
		return false
	var o2 := float(s["oxygen"])
	if breathable:
		o2 = minf(max_oxygen, o2 + cfg.oxygen_refill_per_s * refill_mult * delta)
	elif filtering:
		o2 = minf(max_oxygen, o2 + cfg.filter_refill_per_s * refill_mult * delta)
	else:
		o2 = maxf(0.0, o2 - cfg.oxygen_drain_per_s * o2_drain_mult * delta)
	o2 = minf(o2, max_oxygen)
	s["oxygen"] = o2
	var fed := float(s.get("well_fed", 0.0))
	var need_mult := (cfg.well_fed_drain_mult if fed > 0.0 else 1.0) * needs_drain_mult
	if fed > 0.0:
		s["well_fed"] = maxf(0.0, fed - delta)
	var guard := float(s.get(HEAT_GUARD, 0.0))
	if guard > 0.0:
		s[HEAT_GUARD] = maxf(0.0, guard - delta)
	s["hunger"] = maxf(0.0, float(s["hunger"]) - cfg.hunger_drain_per_s() * need_mult * delta)
	s["thirst"] = maxf(0.0, float(s["thirst"]) - cfg.thirst_drain_per_s() * need_mult * delta)
	var dmg := 0.0
	if o2 <= 0.0:
		dmg += cfg.suffocation_damage_per_s
	if float(s["hunger"]) <= 0.0:
		dmg += cfg.starvation_damage_per_s
	if float(s["thirst"]) <= 0.0:
		dmg += cfg.dehydration_damage_per_s
	var hp := float(s["health"])
	if dmg > 0.0:
		hp -= dmg * delta
	elif float(s["hunger"]) >= cfg.regen_min_hunger and float(s["thirst"]) >= cfg.regen_min_thirst:
		hp = minf(cfg.max_health, hp + cfg.regen_per_s * delta)
	s["health"] = maxf(0.0, hp)
	return hp <= 0.0


## Which need is killing the player right now (for the death cause).
static func dominant_cause(s: Dictionary) -> String:
	if float(s["oxygen"]) <= 0.0:
		return "suffocation"
	if float(s["thirst"]) <= 0.0:
		return "dehydration"
	if float(s["hunger"]) <= 0.0:
		return "starvation"
	return ""


## Returns true if health reached 0.
static func damage(s: Dictionary, amount: float) -> bool:
	if bool(s["dead"]) or amount <= 0.0:
		return false
	s["health"] = maxf(0.0, float(s["health"]) - amount)
	return float(s["health"]) <= 0.0


## Apply {health, oxygen, hunger, thirst} deltas, clamped to [0, max]; "well_fed" (seconds) extends
## the well-fed timer up to that value, "heat_guard" (seconds) the thermal-tonic timer. Negative health effects are clamped at 0; the service handles death.
static func apply_effects(s: Dictionary, effects: Dictionary, max_oxygen: float, cfg: SurvivalConfig) -> void:
	if bool(s["dead"]):
		return
	var maxes := {"health": cfg.max_health, "oxygen": max_oxygen, "hunger": cfg.max_hunger, "thirst": cfg.max_thirst}
	for k: String in maxes:
		if effects.has(k):
			s[k] = clampf(float(s[k]) + float(effects[k]), 0.0, float(maxes[k]))
	if effects.has("well_fed"):
		s["well_fed"] = maxf(float(s.get("well_fed", 0.0)), float(effects["well_fed"]))
	if effects.has(HEAT_GUARD):
		s[HEAT_GUARD] = maxf(float(s.get(HEAT_GUARD, 0.0)), float(effects[HEAT_GUARD]))
