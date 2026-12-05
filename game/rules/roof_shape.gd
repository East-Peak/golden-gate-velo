class_name RoofShape
extends RefCounted
## Roof geometry from a footprint. The footprint's oriented bounding box decides the roof: small,
## nearly rectangular buildings get a hip or gable roof built on that box (with eaves), anything
## else is a flat roof with a parapet. Triangles are in world xz with y measured from the base.

const MAX_PITCHED_AREA_M2 := 450.0
const MAX_PITCHED_SPAN_M := 30.0
const MIN_FILL := 0.8
const PITCH_RISE_PER_HALF_SPAN := 0.55
const MIN_RISE_M := 1.2
const MAX_RISE_M := 4.5
const GABLE_MAX_HALF_SHORT_M := 5.0


## {center: Vector2, axis: Vector2 (unit, along the long side), half: Vector2 (long, short)}
static func oriented_box(pts: PackedVector2Array) -> Dictionary:
	var hull := Geometry2D.convex_hull(pts)
	var best_area := INF
	var best := {}
	for i in hull.size() - 1:
		var edge := hull[i + 1] - hull[i]
		if edge.length() < 0.001:
			continue
		var u := edge.normalized()
		var v := Vector2(-u.y, u.x)
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in hull:
			var a := p.dot(u)
			var b := p.dot(v)
			lo = Vector2(minf(lo.x, a), minf(lo.y, b))
			hi = Vector2(maxf(hi.x, a), maxf(hi.y, b))
		var area := (hi.x - lo.x) * (hi.y - lo.y)
		if area < best_area:
			best_area = area
			var mid := (lo + hi) * 0.5
			best = {"center": u * mid.x + v * mid.y, "axis": u, "half": (hi - lo) * 0.5}
	if best.is_empty():
		return {"center": pts[0], "axis": Vector2.RIGHT, "half": Vector2.ZERO}
	if best.half.y > best.half.x:
		best.axis = Vector2(-best.axis.y, best.axis.x)
		best.half = Vector2(best.half.y, best.half.x)
	return best


## {kind: "hip" | "gable" | "flat", box: oriented_box}
static func plan(pts: PackedVector2Array) -> Dictionary:
	var box := oriented_box(pts)
	var box_area: float = 4.0 * box.half.x * box.half.y
	var area := absf(_area(pts))
	var kind := "flat"
	if box_area > 1.0 and area / box_area >= MIN_FILL and box_area <= MAX_PITCHED_AREA_M2 and box.half.x * 2.0 <= MAX_PITCHED_SPAN_M and pts.size() <= 8:
		kind = "gable" if box.half.y <= GABLE_MAX_HALF_SHORT_M and box.half.x > 1.6 * box.half.y else "hip"
	return {"kind": kind, "box": box}


static func rise(half_short: float) -> float:
	return clampf(half_short * PITCH_RISE_PER_HALF_SPAN, MIN_RISE_M, MAX_RISE_M)


## Sloped roof triangles (winding is the caller's to orient) on the footprint's box grown by the
## eave. "hip" or "gable". Eaves hang a little below the wall top.
static func roof_triangles(pts: PackedVector2Array, kind: String, wall_top: float, eave: float) -> PackedVector3Array:
	var box := oriented_box(pts)
	var hx: float = box.half.x + eave
	var hy: float = box.half.y + eave
	var top := wall_top + rise(box.half.y)
	var eave_y := wall_top - 0.25
	var u: Vector2 = box.axis
	var v := Vector2(-u.y, u.x)
	var c: Vector2 = box.center
	var corner := func(a: float, b: float, y: float) -> Vector3:
		var p: Vector2 = c + u * a + v * b
		return Vector3(p.x, y, p.y)
	var c00: Vector3 = corner.call(-hx, -hy, eave_y)
	var c10: Vector3 = corner.call(hx, -hy, eave_y)
	var c11: Vector3 = corner.call(hx, hy, eave_y)
	var c01: Vector3 = corner.call(-hx, hy, eave_y)
	var out := PackedVector3Array()
	var ridge_half := hx if kind == "gable" else maxf(hx - hy, 0.0)
	var r0: Vector3 = corner.call(-ridge_half, 0.0, top)
	var r1: Vector3 = corner.call(ridge_half, 0.0, top)
	_quad(out, c00, c10, r1, r0)
	_quad(out, c11, c01, r0, r1)
	if kind == "hip":
		out.append_array([c10, c11, r1, c01, c00, r0])
	return out


## The two vertical triangles closing a gable roof's short ends.
static func gable_ends(pts: PackedVector2Array, wall_top: float) -> PackedVector3Array:
	var box := oriented_box(pts)
	var u: Vector2 = box.axis
	var v := Vector2(-u.y, u.x)
	var c: Vector2 = box.center
	var top := wall_top + rise(box.half.y)
	var out := PackedVector3Array()
	for s in [-1.0, 1.0]:
		var e: Vector2 = c + u * (box.half.x * s)
		var p0: Vector2 = e - v * box.half.y
		var p1: Vector2 = e + v * box.half.y
		var peak := Vector3(e.x, top, e.y)
		var a := Vector3(p0.x, wall_top, p0.y)
		var b := Vector3(p1.x, wall_top, p1.y)
		if s > 0.0:
			out.append_array([a, b, peak])
		else:
			out.append_array([b, a, peak])
	return out


static func _quad(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	out.append_array([a, b, c, a, c, d])


static func _area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		s += p.x * q.y - q.x * p.y
	return s * 0.5
