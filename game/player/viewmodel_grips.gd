class_name ViewmodelGrips
extends Resource
## How each item meets the first-person glove, measured against its real mesh by tools/fit_grips.tscn
## (data/config/viewmodel_grips.tres; run the tool again after changing an item model, a profile's grip or
## the arms). An item without an entry still works: it is placed from its bounding box.

const DEFAULT_PATH := "res://data/config/viewmodel_grips.tres"
## The palm's surface and the middle of the hand in the fist's frame (tools/blender/fp_arms.py PALM).
const PALM_X := 0.021
const PALM_Z := 0.0
## A tall item is gripped this far up from its base, so its top stays in view.
const SIDE_HEIGHT := 0.36
## Half the width of the closed fingers.
const HAND_HALF := 0.04
## Digit curls for an item that was never fitted: a loosely open hand.
const OPEN_HAND := -0.75

## item id -> {"mount": Transform3D (item in the fist's frame), "right": curls, "left": curls}
@export var fits: Dictionary = {}


static func load_default() -> ViewmodelGrips:
	var g := load(DEFAULT_PATH) as ViewmodelGrips if ResourceLoader.exists(DEFAULT_PATH) else null
	return g if g != null else ViewmodelGrips.new()


## Item orientation in the fist's frame for a hold style.
static func style_basis(style: String) -> Basis:
	# On the palm the item's up points out of the palm (-X), its right along the thumb side (+Y).
	return Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK) if style == "palm" else Basis.IDENTITY


## Mount for `bounds` (item space): touching the palm and centred on it.
static func from_bounds(style: String, bounds: AABB) -> Transform3D:
	var turn := style_basis(style)
	var box := Transform3D(turn, Vector3.ZERO) * bounds
	var middle := box.get_center()
	if style == "side":
		middle.y = box.position.y + maxf(box.size.y * SIDE_HEIGHT, minf(box.size.y * 0.5, HAND_HALF))
	return Transform3D(turn, Vector3(PALM_X - box.end.x, -middle.y, PALM_Z - middle.z))


static func bounds_of(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var xf := mi.transform
		var up := mi.get_parent() as Node3D
		while up != null and up != model:
			xf = up.transform * xf
			up = up.get_parent() as Node3D
		var box := xf * mi.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out
