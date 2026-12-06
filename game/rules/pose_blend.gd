class_name PoseBlend
extends RefCounted
## A rider pose between two physics ticks. The body is simulated on fixed ticks, but the bike's
## parts are drawn between ticks (physics interpolation), so each rendered frame the skeleton is
## posed from the solves of the last two ticks at the same fraction, and feet and hands stay on
## the pedals and bars at any frame rate. Points and numbers move in a straight line, rotations
## turn evenly (slerp); nested dictionaries (the bones) blend key by key.


## The pose a fraction f (0..1) of the way from tick a to tick b. Keys only in b take b's value.
static func blend(a: Dictionary, b: Dictionary, f: float) -> Dictionary:
	var out := {}
	for key in b:
		out[key] = _mix(a[key], b[key], f) if a.has(key) else b[key]
	return out


static func _mix(a: Variant, b: Variant, f: float) -> Variant:
	if typeof(a) != typeof(b):
		return b
	match typeof(b):
		TYPE_FLOAT, TYPE_VECTOR3:
			return lerp(a, b, f)
		TYPE_BASIS:
			var qa := (a as Basis).get_rotation_quaternion()
			return Basis(qa.slerp((b as Basis).get_rotation_quaternion(), f))
		TYPE_DICTIONARY:
			return blend(a, b, f)
	return b
