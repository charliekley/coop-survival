extends Node
## Headless, conservative camera-space bounds test. Arm skinning still needs visual review.
const STEPS := 18
var checked := 0
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.near = .05
	var vm := Viewmodel.new()
	camera.add_child(vm)
	vm.set_process(false)
	for def: ItemDef in Content.items.values():
		var model := HeldItemModels.build(def)
		vm.set_item(def,model)
		var bounds: Array[AABB] = []
		for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			var to_model := model.global_transform.affine_inverse()*mesh.global_transform
			bounds.append(to_model * mesh.get_aabb())
		var worst := -INF
		var phase := ""
		for pose: String in ["equip","sprint","look_down","use","hold","jump","tap","gather","crate"]:
			for frame in STEPS+1:
				var t := float(frame)/STEPS
				vm._equip_t = t if pose == "equip" else 1.0
				vm._sprint = t if pose == "sprint" else 0.0
				vm._clearance = t if pose == "look_down" else 0.0
				vm._use_t = t if pose == "use" and vm.profile.has_use_motion() else -1.0
				vm._hold = t if pose == "hold" and (vm.profile.hold_on_primary or vm.profile.hold_when_placing) else 0.0
				vm._lift = lerpf(-vm.config.jump_lag,vm.config.landing_rebound,t) if pose == "jump" else 0.0
				vm._walk = vm._sprint
				vm._bob_phase = TAU*t
				if pose in ["tap","gather","crate"]:
					if frame == 0:
						vm._gesture = ""
						vm.gesture(pose)
					vm._gesture_t = t
				vm._apply()
				checked += 1
				var xf := camera.global_transform.affine_inverse()*model.global_transform
				for box: AABB in bounds:
					var z := (xf*box).end.z
					if z > worst:
						worst = z
						phase = pose
		if worst > -camera.near:
			print("Check ",def.id," ",phase," ",worst)
			failures += 1
		vm.set_item(null,null)
	print("Checked %d poses for %d items, %d near-plane candidates" % [checked,Content.items.size(),failures])
	camera.queue_free()
	await get_tree().process_frame
	get_tree().quit()
