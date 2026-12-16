class_name TetherNetwork
extends RefCounted
## Pure logic for oxygen tethers (no nodes): which tethers are linked back to an air source, and
## whether a position is inside the air bubble of a linked tether.
##
## Sources: the escape pod (a tether within `pod_link_range` of it links) and anchor pieces such as
## foundations (a tether within `link_range` links). Tethers link to each other within `link_range`.
## BuildService rebuilds this on every peer whenever pieces change, so clients compute the same result.

var link_range: float = 12.0
var pod_link_range: float = 14.0
var air_radius: float = 6.0

## entity_id -> Vector3 (tether base positions)
var tethers: Dictionary = {}
## Air sources that tethers can link to.
var pod_position: Vector3 = Vector3.INF
var anchors: Array[Vector3] = []

## entity_id -> Vector3 position of what it links to (pod, anchor or parent tether). Active tethers only.
var links: Dictionary = {}


func configure(config: BuildConfig) -> void:
	link_range = config.tether_link_range
	pod_link_range = config.tether_pod_link_range
	air_radius = config.tether_air_radius


## Breadth-first from the sources, so each tether links to the nearest thing that already has air.
func recompute() -> void:
	links.clear()
	var frontier: Array[int] = []
	for id: int in tethers:
		var p: Vector3 = tethers[id]
		var src := _nearest_source(p)
		if src != Vector3.INF:
			links[id] = src
			frontier.append(id)
	while not frontier.is_empty():
		var cur: int = frontier.pop_front()
		var cp: Vector3 = tethers[cur]
		for id: int in tethers:
			if links.has(id):
				continue
			var p: Vector3 = tethers[id]
			if p.distance_to(cp) <= link_range:
				links[id] = cp
				frontier.append(id)


func _nearest_source(p: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d := INF
	if pod_position != Vector3.INF:
		var d := p.distance_to(pod_position)
		if d <= pod_link_range and d < best_d:
			best_d = d
			best = pod_position
	for a: Vector3 in anchors:
		var d := p.distance_to(a)
		if d <= link_range and d < best_d:
			best_d = d
			best = a
	return best


func is_active(entity_id: int) -> bool:
	return links.has(entity_id)


func is_in_air(pos: Vector3) -> bool:
	for id: int in links:
		if (tethers[id] as Vector3).distance_to(pos) <= air_radius:
			return true
	return false
