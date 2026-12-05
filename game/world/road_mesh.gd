class_name RoadMesh
extends RefCounted
## Road ribbons draped on the height field, a few centimeters above it, plus dashed center lines.
## Heights are true; the world node's vertical scale handles exaggeration.

const LIFT_M := 0.08
const LINE_LIFT_M := 0.12
const LINE_WIDTH_M := 0.15
const DASH_M := 3.0
const GAP_M := 4.0
const ASPHALT := Color(0.30, 0.30, 0.32)
const LINE := Color(0.92, 0.85, 0.45)
const NO_LINE_KINDS := ["footway", "path", "cycleway", "track", "service"]


static func build(roads: Array, hf: HeightField) -> Dictionary:
	var asphalt := _Strip.new()
	var lines := _Strip.new()
	for road in roads:
		var pts := PackedVector2Array()
		for p in road.points:
			pts.append(Vector2(p[0], p[2]))
		asphalt.add_ribbon(pts, float(road.width_m) * 0.5, hf, LIFT_M, ASPHALT)
		if not NO_LINE_KINDS.has(road.kind):
			for dash in _dashes(pts):
				lines.add_ribbon(dash, LINE_WIDTH_M * 0.5, hf, LINE_LIFT_M, LINE)
	return {"asphalt": asphalt.to_mesh(), "lines": lines.to_mesh()}


static func _dashes(pts: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var travelled := 0.0
	var current := PackedVector2Array()
	var period := DASH_M + GAP_M
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		var s := 0.0
		while s < seg:
			var phase := fposmod(travelled + s, period)
			var in_dash := phase < DASH_M
			var next := minf(seg, s + ((DASH_M - phase) if in_dash else (period - phase)))
			if in_dash:
				if current.is_empty():
					current.append(a.lerp(b, s / seg))
				current.append(a.lerp(b, next / seg))
			elif not current.is_empty():
				out.append(current)
				current = PackedVector2Array()
			s = next + 0.0001
		travelled += seg
	if current.size() > 1:
		out.append(current)
	return out


class _Strip:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func add_ribbon(pts: PackedVector2Array, half_w: float, hf: HeightField, lift: float, color: Color) -> void:
		var base := verts.size()
		for i in pts.size():
			var a := pts[maxi(i - 1, 0)]
			var b := pts[mini(i + 1, pts.size() - 1)]
			var dir := (b - a).normalized()
			var right := Vector2(-dir.y, dir.x) * half_w
			for side in [-1.0, 1.0]:
				var q: Vector2 = pts[i] + right * side
				verts.append(Vector3(q.x, hf.height_at(q.x, q.y) + lift, q.y))
				colors.append(color)
		for i in pts.size() - 1:
			var l0 := base + i * 2
			var r0 := l0 + 1
			var l1 := l0 + 2
			var r1 := l0 + 3
			# viewed from above with z down the screen: l1, r1, r0 then l1, r0, l0 is clockwise
			indices.append_array([l1, r1, r0, l1, r0, l0])

	func to_mesh() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		if verts.is_empty():
			return mesh
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		normals.fill(Vector3.UP)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
