class_name CreatureBrain
extends RefCounted
## Server-side behaviour of one creature: reads the world through `c.service` snapshots, decides with the
## pure `CreatureAI` functions and drives the creature through `c.set_move()` / `c.bite()`.
## One instance per creature (brains keep their own timers). Never runs on clients.


## The brain for a `CreatureDef.behaviour` id (unknown ids fall back to the stalker brain).
static func for_behaviour(behaviour: String) -> CreatureBrain:
	match behaviour:
		Creature.GRAZER:
			return GrazerBrain.new()
		Creature.AMBUSHER:
			return AmbusherBrain.new()
		Creature.SWARM:
			return SwarmBrain.new()
		Creature.TITAN:
			return TitanBrain.new()
		_:
			return StalkerBrain.new()


## Called once on the server when the creature enters the tree (home is set).
func start(_c: Creature) -> void:
	pass


## Every server step (cheap timers).
func tick(_c: Creature, _delta: float) -> void:
	pass


## At `params.decision_interval`; `dt` is the time since the last decision.
func decide(_c: Creature, _dt: float) -> void:
	pass


## The creature was hurt (after health was reduced).
func on_hurt(_c: Creature, _attacker_key: String, _attacker_pos: Vector3) -> void:
	pass


## The horizon giant sounded at `from`: true if this creature stopped for it (then `decide` is skipped).
func listens(_c: Creature, _from: Vector3) -> bool:
	return false


## A random idle duration from params `<prefix>_min` / `<prefix>_max`.
static func idle_time(c: Creature, prefix: String) -> float:
	return c.rng.randf_range(c.p(prefix + "_min", 1.0), maxf(c.p(prefix + "_max", 2.0), 1.1))
