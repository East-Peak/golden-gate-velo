class_name StructureMesh
extends RefCounted
## Plain shapes for roads off the ground: a bridge road is a deck slab (asphalt top at the road's
## surface, concrete sides and underside DECK_DEPTH_M deep); a tunnel road is a box tube (asphalt
## floor, walls and ceiling up to the clear height), drawn from both sides so the mouth reads from
## outside. One quad set per centerline segment; correctness, not beauty.

const DECK_DEPTH_M := 1.2
const ASPHALT := Color(0.40, 0.40, 0.41)
const CONCRETE := Color(0.66, 0.64, 0.60)


## Surface arrays for the road ([] for a ground road). With a clip, only segments starting inside it.
static func build(road: Dictionary, clear_height_m: float, clip: Rect2 = Rect2()) -> Array:
	var level := Route.level_of(road)
	if level == "ground":
		return []
	var s := _Quads.new()
	var pts: Array = road.points
	var half := float(road.width_m) * 0.5
	for i in pts.size() - 1:
		var a := Vector3(pts[i][0], pts[i][1], pts[i][2])
		var b := Vector3(pts[i + 1][0], pts[i + 1][1], pts[i + 1][2])
		if clip.has_area() and not clip.has_point(Vector2(a.x, a.z)):
			continue
		var dir := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
		var side := Vector3(-dir.z, 0.0, dir.x) * half
		if level == "bridge":
			var down := Vector3(0.0, -DECK_DEPTH_M, 0.0)
			s.quad(a - side, a + side, b + side, b - side, ASPHALT, false)  # top
			s.quad(a - side + down, b - side + down, b + side + down, a + side + down, CONCRETE, false)  # underside
			s.quad(a + side, a + side + down, b + side + down, b + side, CONCRETE, false)
			s.quad(a - side, b - side, b - side + down, a - side + down, CONCRETE, false)
		else:
			var up := Vector3(0.0, clear_height_m, 0.0)
			s.quad(a - side, a + side, b + side, b - side, ASPHALT, true)  # floor
			s.quad(a - side + up, b - side + up, b + side + up, a + side + up, CONCRETE, true)  # ceiling
			s.quad(a + side, a + side + up, b + side + up, b + side, CONCRETE, true)
			s.quad(a - side, b - side, b - side + up, a - side + up, CONCRETE, true)
	return s.to_arrays() if not s.verts.is_empty() else []


class _Quads:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	## a, b, c, d clockwise seen from the front (Godot's front face); both_sides adds the back.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, both_sides: bool) -> void:
		_face([a, b, c, d], color)
		if both_sides:
			_face([d, c, b, a], color)

	func _face(q: Array, color: Color) -> void:
		var p0: Vector3 = q[0]
		var n := (q[1] - p0).cross(q[2] - p0).normalized() as Vector3  # clockwise from the front
		var base := verts.size()
		for v in q:
			verts.append(v)
			normals.append(n)
			colors.append(color)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	func to_arrays() -> Array:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays
