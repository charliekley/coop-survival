extends Node
## Fits every item to the first-person gloves and saves data/config/viewmodel_grips.tres: items held by
## "palm" or "side" profiles are pushed against the palm, then each digit closes until it touches.
##   godot --headless --path . res://tools/fit_grips.tscn [-- --only=rope,medkit]

## Fabric gives this much where it presses on the item.
const PALM_PRESS := 0.0015
const DIGIT_PRESS := 0.0025
const STEP := 0.0015
const CURL_STEP := 0.05
const OPEN := -1.25
## How far a digit may close when nothing stops it, per hold style.
const CLOSE_LIMIT := {"": 0.3, "side": 0.25, "palm": -0.6}
## On the palm the thumb stays out of the way of the view.
const PALM_THUMB_LIMIT := -0.75


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	var grips := ViewmodelGrips.load_default()
	var camera := Camera3D.new()
	add_child(camera)
	var vm := Viewmodel.new()
	camera.add_child(vm)
	vm.set_process(false)
	for def: ItemDef in Content.items.values():
		if not only.is_empty() and def.id not in only:
			continue
		grips.fits.erase(def.id)
		vm._grips = grips
		var model := HeldItemModels.build(def)
		vm.set_item(def, model)
		vm._equip_t = 1.0
		vm._apply()
		var shapes := HandProbe.shapes_of(model)
		var fit := {}
		if vm.profile.hold_style != "":
			fit["mount"] = _seat(vm.get_right_arm(), vm._mount.transform, shapes)
			vm._mount.transform = fit.mount
		fit["right"] = _close(vm.get_right_arm(), model, shapes, vm.profile.hold_style)
		if vm.profile.two_handed:
			fit["left"] = _close(vm.get_left_arm(), model, shapes, "")
		grips.fits[def.id] = fit
		vm.set_item(null, null)
	ResourceSaver.save(grips, ViewmodelGrips.DEFAULT_PATH)
	print("Fitted %d items" % grips.fits.size())
	get_tree().quit()


## Moves the item along the palm's normal until it just presses on the palm.
func _seat(arm: ViewmodelArm, mount: Transform3D, shapes: Array) -> Transform3D:
	var digits := PackedInt32Array()
	var data := HandProbe.skinned(arm, digits, true)
	var points: PackedVector3Array = data[0]
	digits = data[1]
	var palm := PackedVector3Array()
	for i in points.size():
		if digits[i] == 5 and points[i].x < 0.045:
			palm.append(points[i])
	var out := mount
	out.origin.x -= 0.03
	for k in 60:
		var next := out
		next.origin.x += STEP
		var to_item := next.affine_inverse()
		for p: Vector3 in palm:
			if HandProbe.sink(shapes, to_item * p) > PALM_PRESS:
				return out
		# Nothing met the palm (a ring, a thin rod): stop at its surface.
		if next.origin.x > mount.origin.x + 0.012:
			return next
		out = next
	return out


func _close(arm: ViewmodelArm, model: Node3D, shapes: Array, style: String) -> PackedFloat32Array:
	var best := PackedFloat32Array()
	best.resize(5)
	best.fill(OPEN)
	var least: Array[float] = [INF, INF, INF, INF, INF]
	var going := [true, true, true, true, true]
	var to_item := model.global_transform.affine_inverse() * arm.global_transform
	var base := arm.curl
	var c := OPEN
	var limit := float(CLOSE_LIMIT[style])
	while c <= limit + 0.001:
		var all := PackedFloat32Array()
		all.resize(5)
		all.fill(c - base)
		arm.set_fit(all)
		arm.set_curl(base)
		var digits := PackedInt32Array()
		var data := HandProbe.skinned(arm, digits, true)
		var points: PackedVector3Array = data[0]
		digits = data[1]
		var deep: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
		for i in points.size():
			var d := digits[i]
			if d < 5 and going[d]:
				deep[d] = maxf(deep[d], HandProbe.sink(shapes, to_item * points[i]))
		for d in 5:
			if not going[d]:
				continue
			if style == "palm" and d == 4 and c > PALM_THUMB_LIMIT:
				continue
			if deep[d] <= DIGIT_PRESS:
				least[d] = 0.0
				best[d] = snappedf(c - base, 0.01)
			elif least[d] == 0.0:
				going[d] = false
			elif deep[d] < least[d]:
				# Opening wide already meets the item: keep the shallowest until a clear pose turns up.
				least[d] = deep[d]
				best[d] = snappedf(c - base, 0.01)
		c += CURL_STEP
	return best
