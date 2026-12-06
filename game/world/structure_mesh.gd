class_name StructureMesh
extends RefCounted
## Plain solids for roads off the ground. A bridge road is a deck slab: asphalt top at the road's
## surface, concrete sides and underside DECK_DEPTH_M deep. A tunnel road is a box tube with walls
## TunnelCut.WALL_M thick: its outside fills the corridor the ground is cut from (the road's width,
## up to the clear height), its inside is the bore, and a face closes the wall at each mouth so the
## opening reads from outside. The cross-section is swept along the centerline with mitered joints,
## so neighboring segments share their corners (no gap, overlap or crease at a bend), and every face
## is single-sided, facing out of the solid, with smooth normals around the section.

const DECK_DEPTH_M := 1.2
const ASPHALT := Color(0.40, 0.40, 0.41)
const CONCRETE := Color(0.66, 0.64, 0.60)
const BORE_WALL := Color(0.34, 0.33, 0.31)  # the inside of a tube is out of the sun: darker, ceiling darkest
const BORE_CEILING := Color(0.24, 0.23, 0.22)
const MAX_MITER := 2.0  # a joint's corners sit no farther out than this many half widths


## Surface arrays for the road ([] for a ground road). With a clip, only segments starting inside it.
static func build(road: Dictionary, clear_height_m: float, clip: Rect2 = Rect2()) -> Array:
	var level := Route.level_of(road)
	if level == "ground":
		return []
	var pts: Array[Vector3] = []
	for p in road.points:
		pts.append(Vector3(p[0], p[1], p[2]))
	var half := float(road.width_m) * 0.5
	var w := TunnelCut.WALL_M
	# rings of (across, up) corners, counterclockwise looking along the road; the first edge is the floor
	var rings: Array = []
	if level == "bridge":
		rings.append([Vector2(-half, -DECK_DEPTH_M), Vector2(half, -DECK_DEPTH_M), Vector2(half, 0.0), Vector2(-half, 0.0)])
	else:
		rings.append([Vector2(-half, -w), Vector2(half, -w), Vector2(half, clear_height_m), Vector2(-half, clear_height_m)])
		rings.append([Vector2(-half + w, 0.0), Vector2(half - w, 0.0), Vector2(half - w, clear_height_m - w), Vector2(-half + w, clear_height_m - w)])
	# colors of each ring's faces, in ring order: floor, right, top, left
	var faces: Array = [[CONCRETE, CONCRETE, ASPHALT, CONCRETE]] if level == "bridge" else [[CONCRETE, CONCRETE, CONCRETE, CONCRETE], [ASPHALT, BORE_WALL, BORE_CEILING, BORE_WALL]]
	var s := _Solid.new(pts)
	for i in pts.size() - 1:
		if clip.has_area() and not clip.has_point(Vector2(pts[i].x, pts[i].z)):
			continue
		for r in rings.size():
			s.sweep(i, rings[r], r == 0, faces[r])
		if i == 0:
			s.cap(0, rings, -1.0)
		if i == pts.size() - 2:
			s.cap(pts.size() - 1, rings, 1.0)
	return s.to_arrays() if not s.verts.is_empty() else []


class _Solid:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var _pts: Array[Vector3]
	var _side: Array[Vector3] = []  # per point: the mitered across offset for one meter of half width
	var _normal: Array[Vector3] = []  # per point: the unit across direction (wall normals)
	var _along: Array[Vector3] = []  # per point: the unit direction along the road

	func _init(pts: Array[Vector3]) -> void:
		_pts = pts
		var n := pts.size()
		for i in n:
			var d_in := _flat(pts[maxi(i - 1, 0)], pts[maxi(i, 1)])
			var d_out := _flat(pts[mini(i, n - 2)], pts[mini(i + 1, n - 1)])
			var a := _across(d_in)
			var b := _across(d_out)
			var mid := (a + b).normalized() if (a + b).length() > 0.001 else b
			_normal.append(mid)
			_side.append(mid / maxf(mid.dot(b), 1.0 / MAX_MITER))
			_along.append((d_in + d_out).normalized() if (d_in + d_out).length() > 0.001 else d_out)

	static func _flat(a: Vector3, b: Vector3) -> Vector3:
		return Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()

	static func _across(d: Vector3) -> Vector3:
		return Vector3(-d.z, 0.0, d.x)

	func _at(i: int, c: Vector2) -> Vector3:
		return _pts[i] + _side[i] * c.x + Vector3(0.0, c.y, 0.0)

	## The section edge c0-c1's normal at point i (into the solid's outside: away from the ring's
	## middle for the outer ring, into the bore for the inner one).
	func _edge_normal(i: int, c0: Vector2, c1: Vector2, outer: bool) -> Vector3:
		var e := c1 - c0
		var n2 := Vector2(e.y, -e.x).normalized()  # right of the edge: outward for a counterclockwise ring
		if not outer:
			n2 = -n2
		return (_normal[i] * n2.x + Vector3(0.0, n2.y, 0.0)).normalized()

	## The faces of one ring between points i and i + 1, colored in ring order.
	func sweep(i: int, ring: Array, outer: bool, colors_: Array) -> void:
		for k in ring.size():
			var c0: Vector2 = ring[k]
			var c1: Vector2 = ring[(k + 1) % ring.size()]
			var color: Color = colors_[k]
			var q := [_at(i, c0), _at(i, c1), _at(i + 1, c1), _at(i + 1, c0)]
			var n := [_edge_normal(i, c0, c1, outer), _edge_normal(i, c0, c1, outer), _edge_normal(i + 1, c0, c1, outer), _edge_normal(i + 1, c0, c1, outer)]
			_quad(q, n, color)

	## The end face at point i, facing `facing` along the road (-1 at the start, 1 at the end):
	## the deck's end, or the tube wall's ring between its outside and its bore.
	func cap(i: int, rings: Array, facing: float) -> void:
		var out := _along[i] * facing
		var outer: Array = rings[0]
		if rings.size() == 1:
			var q := [_at(i, outer[0]), _at(i, outer[1]), _at(i, outer[2]), _at(i, outer[3])]
			_quad(q, [out, out, out, out], CONCRETE)
			return
		var inner: Array = rings[1]
		for k in outer.size():
			var q := [_at(i, outer[k]), _at(i, outer[(k + 1) % 4]), _at(i, inner[(k + 1) % 4]), _at(i, inner[k])]
			_quad(q, [out, out, out, out], CONCRETE)

	## A quad given in either order, wound so its front faces along the normals (Godot's front face
	## is clockwise as seen: its (q2 - q0) x (q1 - q0) points at the viewer).
	func _quad(q: Array, n: Array, color: Color) -> void:
		var want: Vector3 = n[0] + n[1] + n[2] + n[3]
		var front: Vector3 = (q[2] - q[0]).cross(q[1] - q[0])
		if front.dot(want) < 0.0:
			q = [q[3], q[2], q[1], q[0]]
			n = [n[3], n[2], n[1], n[0]]
		var base := verts.size()
		for k in 4:
			verts.append(q[k])
			normals.append(n[k])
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
