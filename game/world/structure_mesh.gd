class_name StructureMesh
extends RefCounted
## Plain shapes for roads off the ground, swept along the centerline with mitered joints, so
## neighboring segments share their corners (no gap, overlap or crease at a bend); every face is
## single-sided with smooth normals around the section. A bridge road is a closed deck slab:
## asphalt top at the road's surface, concrete sides and underside DECK_DEPTH_M deep. A tunnel road
## is only its bore, the inside faces up to the ceilings TunnelRoof gives (darker than daylight),
## its walls TunnelCut.WALL_M in from the corridor's edge, and a face at each mouth from the bore
## out to the corridor's edge and a roof above the ceiling; before a mouth with an apron
## (TunnelApron), its floor and a retaining wall up to the ground along each side, faced both ways.
## Nothing else outside the bore is drawn, so however thin the ground over it, no part of a tunnel
## shows above the ground.

const DECK_DEPTH_M := 1.2
const ASPHALT := Color(0.40, 0.40, 0.41)
const CONCRETE := Color(0.66, 0.64, 0.60)
# The inside of a tube is out of the sun, and no shadow reaches it: its faces carry alpha 0, which
# the world's toon material reads as no sunlight (only the sky's fill); darker, ceiling darkest.
const BORE_FLOOR := Color(ASPHALT, 0.0)
const BORE_WALL := Color(0.34, 0.33, 0.31, 0.0)
const BORE_CEILING := Color(0.24, 0.23, 0.22, 0.0)
const MAX_MITER := 2.0  # a joint's corners sit no farther out than this many half widths


## Surface arrays for the road ([] for a ground road). A tunnel needs its ceilings (the y of its
## bore's ceiling at each point) and may have steps (how far the ground stands above its floor at
## the start and end mouths: a sill closes each) and aprons (TunnelApron.of, per mouth). With a clip,
## only segments starting inside it.
static func build(road: Dictionary, ceilings: PackedFloat32Array = PackedFloat32Array(), clip: Rect2 = Rect2(), steps: Vector2 = Vector2.ZERO, aprons: Array = []) -> Array:
	var level := Route.level_of(road)
	if level == "ground":
		return []
	var pts: Array[Vector3] = []
	for p in road.points:
		pts.append(Vector3(p[0], p[1], p[2]))
	var half := float(road.width_m) * 0.5
	var w := TunnelCut.WALL_M
	# per point, the swept ring and the outline of a mouth face around it: (across, up) corners,
	# counterclockwise looking along the road, the floor edge first
	var rings: Array = []
	var outlines: Array = []
	for i in pts.size():
		if level == "bridge":
			rings.append([Vector2(-half, -DECK_DEPTH_M), Vector2(half, -DECK_DEPTH_M), Vector2(half, 0.0), Vector2(-half, 0.0)])
		else:
			var up := ceilings[i] - pts[i].y
			rings.append([Vector2(-half + w, 0.0), Vector2(half - w, 0.0), Vector2(half - w, up), Vector2(-half + w, up)])
			outlines.append([Vector2(-half, -w), Vector2(half, -w), Vector2(half, up + w), Vector2(-half, up + w)])
	var bridge := level == "bridge"
	var colors: Array = [CONCRETE, CONCRETE, ASPHALT, CONCRETE] if bridge else [BORE_FLOOR, BORE_WALL, BORE_CEILING, BORE_WALL]
	var s := _Solid.new(pts)
	var last := pts.size() - 1
	for i in last:
		if clip.has_area() and not clip.has_point(Vector2(pts[i].x, pts[i].z)):
			continue
		s.sweep(i, rings[i], rings[i + 1], bridge, colors)
		for end in [0, last]:
			if i == mini(end, last - 1):
				var facing := -1.0 if end == 0 else 1.0
				s.cap(end, rings[end], [] if bridge else outlines[end], facing)
				var step := steps.x if end == 0 else steps.y
				if not bridge and step > 0.0:
					var sill: Array = rings[end]
					s.sill(end, sill[0], sill[1], step, -facing)
				var apron: Dictionary = aprons[0 if end == 0 else 1] if aprons.size() == 2 else {}
				if not bridge and not apron.is_empty():
					s.apron(apron)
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

	## The section edge c0-c1's normal at point i: away from the ring's middle for a solid (outer),
	## toward it for a bore.
	func _edge_normal(i: int, c0: Vector2, c1: Vector2, outer: bool) -> Vector3:
		var e := c1 - c0
		var n2 := Vector2(e.y, -e.x).normalized()  # right of the edge: outward for a counterclockwise ring
		if not outer:
			n2 = -n2
		return (_normal[i] * n2.x + Vector3(0.0, n2.y, 0.0)).normalized()

	## The faces between ring a at point i and ring b at point i + 1, colored in ring order.
	func sweep(i: int, a: Array, b: Array, outer: bool, colors_: Array) -> void:
		for k in a.size():
			var k1 := (k + 1) % a.size()
			var q := [_at(i, a[k]), _at(i, a[k1]), _at(i + 1, b[k1]), _at(i + 1, b[k])]
			var na := _edge_normal(i, a[k], a[k1], outer)
			var nb := _edge_normal(i + 1, b[k], b[k1], outer)
			_quad(q, [na, na, nb, nb], colors_[k])

	## The end face at point i, facing `facing` along the road (-1 at the start, 1 at the end): the
	## whole ring (a deck's end), or with an outline, the frame between the outline and the ring.
	func cap(i: int, ring: Array, outline: Array, facing: float) -> void:
		var out := _along[i] * facing
		if outline.is_empty():
			_quad([_at(i, ring[0]), _at(i, ring[1]), _at(i, ring[2]), _at(i, ring[3])], [out, out, out, out], CONCRETE)
			return
		for k in outline.size():
			var k1 := (k + 1) % outline.size()
			_quad([_at(i, outline[k]), _at(i, outline[k1]), _at(i, ring[k1]), _at(i, ring[k])], [out, out, out, out], CONCRETE)

	## A face across the mouth at point i from the floor corners c0, c1 up by `step`, facing
	## `facing` along the road (back into the bore).
	func sill(i: int, c0: Vector2, c1: Vector2, step: float, facing: float) -> void:
		var n := _along[i] * facing
		var up := Vector2(0.0, step)
		_quad([_at(i, c0), _at(i, c1), _at(i, c1 + up), _at(i, c0 + up)], [n, n, n, n], ASPHALT)

	## An apron: its floor, and along each side a wall from the floor to a roof's thickness over the
	## ground there, faced both ways so nothing is seen through it.
	func apron(a: Dictionary) -> void:
		var at: Vector3 = a.at
		var out3 := Vector3(a.out.x, 0.0, a.out.y)
		var side3 := Vector3(a.side.x, 0.0, a.side.y)
		var half := float(a.half)
		var length := float(a.length)
		var n := ceili(length / TunnelApron.STEP_M - 0.0001)
		var p := func(across: float, along: float, y: float) -> Vector3: return Vector3(at.x, y, at.z) + side3 * across + out3 * along
		for j in n:
			var d0 := j * TunnelApron.STEP_M
			var d1 := minf(d0 + TunnelApron.STEP_M, length)
			var y0 := TunnelApron.floor_at(a, d0)
			var y1 := TunnelApron.floor_at(a, d1)
			var up := [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
			_quad([p.call(-half, d0, y0), p.call(half, d0, y0), p.call(half, d1, y1), p.call(-half, d1, y1)], up, ASPHALT)
			for sgn in [1.0, -1.0]:
				var ground: PackedFloat32Array = a.left if sgn > 0.0 else a.right
				var t0 := maxf(ground[mini(j, ground.size() - 1)], y0) + TunnelCut.WALL_M
				var t1 := maxf(ground[mini(j + 1, ground.size() - 1)], y1) + TunnelCut.WALL_M
				var q := [p.call(sgn * half, d0, y0), p.call(sgn * half, d1, y1), p.call(sgn * half, d1, t1), p.call(sgn * half, d0, t0)]
				for face in [side3, -side3]:
					_quad(q, [face, face, face, face], CONCRETE)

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
