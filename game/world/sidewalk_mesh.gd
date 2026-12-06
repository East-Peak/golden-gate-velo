class_name SidewalkMesh
extends RefCounted
## Meshes a Sidewalk plan on the ground: pale concrete from the curb to the building line, a curb face
## standing CURB_H above the gutter, and at driveway cuts the curb dropped and the first strip ramped.
## One surface in vertex colors (the world's toon material).

const CURB_H := 0.15
const CUT_H := 0.03
const RAMP_M := 0.9
const STEP_M := 2.0
const CONCRETE := Color(0.72, 0.71, 0.68)
const CURB_TOP := Color(0.78, 0.77, 0.74)
const CURB_FACE := Color(0.60, 0.59, 0.56)


## ground(p: Vector2) -> float: the drawn ground height at p.
static func build(plan: Dictionary, center: PackedVector2Array, ground: Callable) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var run := PackedFloat32Array([0.0])
	for i in range(1, center.size()):
		run.append(run[i - 1] + center[i].distance_to(center[i - 1]))
	for side: Dictionary in plan.sides:
		var rows: Array = []   # [curb point, ramp point, back point, curb top height above ground]
		for i in center.size() - 1:
			var n := maxi(1, ceili((run[i + 1] - run[i]) / STEP_M))
			for k in n + (1 if i == center.size() - 2 else 0):
				var f := float(k) / n
				var s := lerpf(run[i], run[i + 1], f)
				var c: Vector2 = (side.curb[i] as Vector2).lerp(side.curb[i + 1], f)
				var b: Vector2 = (side.back[i] as Vector2).lerp(side.back[i + 1], f)
				var r := c + (b - c).normalized() * minf(RAMP_M, c.distance_to(b) * 0.5)
				rows.append([c, r, b, CUT_H if _in_cut(s, side.cuts) else CURB_H])
		for j in rows.size() - 1:
			_strip(st, rows[j], rows[j + 1], ground)
	st.generate_normals()
	return st.commit()


static func _in_cut(s: float, cuts: Array) -> bool:
	for c: Vector2 in cuts:
		if s >= c.x and s <= c.y:
			return true
	return false


static func _strip(st: SurfaceTool, a: Array, b: Array, ground: Callable) -> void:
	var y := func(p: Vector2, lift: float) -> Vector3: return Vector3(p.x, float(ground.call(p)) + lift, p.y)
	var ca: Vector3 = y.call(a[0], a[3])
	var cb: Vector3 = y.call(b[0], b[3])
	var ra: Vector3 = y.call(a[1], CURB_H)
	var rb: Vector3 = y.call(b[1], CURB_H)
	var ba: Vector3 = y.call(a[2], CURB_H)
	var bb: Vector3 = y.call(b[2], CURB_H)
	var ga: Vector3 = y.call(a[0], -0.05)
	var gb: Vector3 = y.call(b[0], -0.05)
	var street: Vector2 = (a[0] as Vector2) - (a[1] as Vector2)
	_quad(st, ca, cb, rb, ra, CURB_TOP, Vector3.UP)
	_quad(st, ra, rb, bb, ba, CONCRETE, Vector3.UP)
	_quad(st, ga, gb, cb, ca, CURB_FACE, Vector3(street.x, 0.0, street.y))


## A quad whose front faces `facing`: front faces wind clockwise (the cross product points away).
static func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color, facing: Vector3) -> void:
	for t: Array in [[p0, p1, p2], [p0, p2, p3]]:
		var n: Vector3 = (t[1] - t[0]).cross(t[2] - t[0])
		if n.dot(facing) > 0.0:
			t = [t[0], t[2], t[1]]
		for v: Vector3 in t:
			st.set_color(color)
			st.add_vertex(v)
