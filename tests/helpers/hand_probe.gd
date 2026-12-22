class_name HandProbe
extends RefCounted
## Measures the skinned first-person glove against item meshes (tools/pose_audit.gd, tools/fit_grips.gd).


## The arm's vertices as posed now, in the arm's space. Pass `digits` to also get which part each
## vertex mostly belongs to: 0..3 = index..pinky, 4 = thumb, 5 = palm, 6 = wrist and sleeve.
static func skinned(arm: ViewmodelArm, digits: PackedInt32Array = PackedInt32Array(), want_digits := false) -> Array:
	var out := PackedVector3Array()
	var skeleton := arm.get_skeleton()
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null:
			continue
		var bones: Array[Transform3D] = []
		var parts := PackedInt32Array()
		for b in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(b)
			if bone < 0:
				bone = skeleton.find_bone(mi.skin.get_bind_name(b))
			bones.append(skeleton.get_bone_global_pose(bone) * mi.skin.get_bind_pose(b))
			parts.append(_part_of(skeleton.get_bone_name(bone)))
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weight: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := index.size() / maxi(points.size(), 1)
			for i in points.size():
				var p := Vector3.ZERO
				var top := 0.0
				var part := 6
				for k in per:
					var w := weight[i * per + k]
					if w > 0.0:
						p += (bones[index[i * per + k]] * points[i]) * w
						if w > top:
							top = w
							part = parts[index[i * per + k]]
				out.append(p)
				if want_digits:
					digits.append(part)
	return [out, digits]


static func _part_of(bone_name: String) -> int:
	for i in ViewmodelArm.FINGERS.size():
		if bone_name.begins_with(ViewmodelArm.FINGERS[i]):
			return i
	if bone_name.begins_with(ViewmodelArm.THUMB):
		return 4
	return 5 if bone_name.begins_with(ViewmodelArm.HAND) else 6


## [transform to `root`, TriangleMesh, faces] for every mesh of an item model.
static func shapes_of(model: Node3D) -> Array:
	var out: Array = []
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh != null and mi.visible:
			var shape := mi.mesh.generate_triangle_mesh()
			if shape != null:
				out.append([model.global_transform.affine_inverse() * mi.global_transform, shape, shape.get_faces(),
					mi.get_aabb().grow(0.001)])
	return out


## How deep `p` (item space) is inside the item; 0 outside.
static func sink(shapes: Array, p: Vector3) -> float:
	var worst := 0.0
	for s: Array in shapes:
		var q := (s[0] as Transform3D).affine_inverse() * p
		if (s[3] as AABB).has_point(q):
			worst = maxf(worst, depth(s[1], s[2], q))
	return worst


## Signed distance estimate along the axes: positive inside the mesh, negative outside.
static func depth(shape: TriangleMesh, faces: PackedVector3Array, p: Vector3) -> float:
	var best := INF
	var inside := 0
	for dir: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var hit := shape.intersect_ray(p, dir)
		if hit.is_empty():
			continue
		best = minf(best, p.distance_to(hit.position))
		# hit.normal always faces the ray, so take the side from the winding (clockwise = front).
		var i := int(hit.face_index) * 3
		if dir.dot((faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i])) > 0.0:
			inside += 1
	# A ray can slip along an edge, so five of six is enough.
	return best if inside >= 5 else -best
