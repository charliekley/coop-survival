class_name Codec
extends RefCounted
## Helpers to convert engine types to/from JSON-safe values for saves and RPC payloads.
## JSON has no Vector3/Transform3D, and all numbers come back as float: use these helpers.


static func v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func to_v3(a: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		var arr: Array = a
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if a is Vector3:
		return a
	return fallback


static func xform(t: Transform3D) -> Array:
	var b: Basis = t.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, t.origin.x, t.origin.y, t.origin.z]


static func to_xform(a: Variant) -> Transform3D:
	if a is Transform3D:
		return a
	if not (a is Array) or (a as Array).size() < 12:
		return Transform3D.IDENTITY
	var f: Array = a
	var b := Basis(Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8]))
	return Transform3D(b, Vector3(f[9], f[10], f[11]))


## Convert a Dictionary of String -> number (JSON floats) to String -> int.
static func int_dict(d: Variant) -> Dictionary:
	var out: Dictionary = {}
	if d is Dictionary:
		for k: Variant in (d as Dictionary):
			out[str(k)] = int((d as Dictionary)[k])
	return out


static func str_array(a: Variant) -> Array[String]:
	var out: Array[String] = []
	if a is Array or a is PackedStringArray:
		for x: Variant in a:
			out.append(str(x))
	return out
