class_name BuildingGeometry
extends RefCounted
## One building as raw triangle arrays in world space. Two surfaces: walls (window grid UVs) and roofs.
## Walls run a few meters below the base so a sloping site never shows a gap.
## The height rule, for every drawn building (this batch, the tile streamer's, FacadeGeometry's): drawn
## vertices sit at their true height (base_y + height above the base), UV2.x carries base_y, and the
## shaders (building, toon, outline hull, facade) add (look_exag - 1) * base_y, so the box stands on the
## exaggerated ground unstretched. Collider faces (`wall_faces`) are relative to the base: their body is
## placed at base_y * exaggeration, which puts them where the walls are drawn. Closed meshes get radial
## smooth normals in CUSTOM0 for the outline hull.
##   wall UV  = (bays along the wall, floors above the base course); UV2 = (base_y, top in floors)
##   roof UV2 = (base_y, 0)

const BAY_M := 2.8
const FLOOR_M := 3.2
const BASE_COURSE_M := 0.9
const MIN_WALL_M := 3.0
const PARAPET_M := 0.45
const EAVE_M := 0.55
const NO_WINDOWS := 5.0  # added to a floors coordinate that must stay clear of windows

var walls := _Surface.new()
var roofs := _Surface.new()
var wall_faces := PackedVector3Array()  # for a collision shape
var top_m := 0.0


## footprint: Array of [x, z]; wall_color / roof_color: sRGB. roof_kind "auto" picks from the shape.
func add(footprint: Array, height_m: float, base_y: float, skirt_m: float, wall_color: Color, roof_color: Color, roof_kind: String = "auto") -> void:
	var pts := PackedVector2Array()
	for p in footprint:
		pts.append(Vector2(p[0], p[1]))
	if pts.size() > 1 and pts[0].is_equal_approx(pts[pts.size() - 1]):
		pts.remove_at(pts.size() - 1)
	if pts.size() < 3:
		return
	if _signed_area(pts) < 0.0:
		pts.reverse()
	var w0 := walls.verts.size()
	var r0 := roofs.verts.size()
	var plan := RoofShape.plan(pts)
	var kind: String = plan.kind if roof_kind == "auto" else roof_kind
	var wall_h := height_m
	if kind != "flat":
		wall_h = maxf(height_m - 0.6 * RoofShape.rise(plan.box.half.y), MIN_WALL_M)
	var top_floors := (wall_h - BASE_COURSE_M) / FLOOR_M
	var floors := floorf(top_floors - 0.16)
	var rim := wall_h + (PARAPET_M if kind == "flat" else 0.0)
	var center := Vector2.ZERO
	for p in pts:
		center += p
	center /= pts.size()
	var mid := Vector3(center.x, rim * 0.5, center.y)
	walls.hull_center = mid
	roofs.hull_center = mid
	var uv2 := Vector2(base_y, top_floors)
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var edge_len := a.distance_to(b)
		if edge_len < 0.05:
			continue
		var bays := maxf(1.0, roundf(edge_len / BAY_M))
		var yb := -skirt_m
		var v_top := (rim - BASE_COURSE_M) / FLOOR_M
		var v_bot := (yb - BASE_COURSE_M) / FLOOR_M
		var a_top := Vector3(a.x, rim, a.y)
		var a_bot := Vector3(a.x, yb, a.y)
		var b_top := Vector3(b.x, rim, b.y)
		var b_bot := Vector3(b.x, yb, b.y)
		walls.quad(a_top, a_bot, b_bot, b_top, Vector2(0, v_top), Vector2(0, v_bot), Vector2(bays, v_bot), Vector2(bays, v_top), wall_color, uv2, mid, true)
		wall_faces.append_array([a_top, a_bot, b_bot, a_top, b_bot, b_top])
		if kind == "flat":
			# the parapet's inner face, so the rim reads from above
			var low_a := Vector3(a.x, wall_h, a.y)
			var low_b := Vector3(b.x, wall_h, b.y)
			var no := Vector2(0, floors + NO_WINDOWS)
			var out_mid := (a + b) * 0.5
			out_mid += (out_mid - center) * 3.0
			walls.quad(a_top, b_top, low_b, low_a, no, no, no, no, wall_color * 0.9, uv2, Vector3(out_mid.x, rim, out_mid.y), false)
	if kind == "flat":
		var tri := Geometry2D.triangulate_polygon(pts)
		for k in range(0, tri.size(), 3):
			roofs.tri(_v(pts[tri[k]], wall_h), _v(pts[tri[k + 1]], wall_h), _v(pts[tri[k + 2]], wall_h), roof_color, Vector2(base_y, 0), mid, true)
		top_m = rim
	else:
		var sloped := RoofShape.roof_triangles(pts, kind, wall_h, EAVE_M)
		for k in range(0, sloped.size(), 3):
			roofs.tri(sloped[k], sloped[k + 1], sloped[k + 2], roof_color, Vector2(base_y, 0), mid, true)
		if kind == "gable":
			var ends := RoofShape.gable_ends(pts, wall_h)
			var no2 := Vector2(0, floors + 0.3)
			for k in range(0, ends.size(), 3):
				walls.tri(ends[k], ends[k + 1], ends[k + 2], wall_color, uv2, mid, true, no2)
		top_m = wall_h + RoofShape.rise(plan.box.half.y)
	walls.raise(w0, base_y)
	roofs.raise(r0, base_y)


static func _v(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


static func _signed_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


## Growing triangle soup with all the per-vertex arrays.
class _Surface:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var smooth := PackedFloat32Array()
	var hull_center := Vector3.ZERO

	## Outward-facing quad. The caller lists corners; windings are fixed to face away from `inside`.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color, uv2: Vector2, inside: Vector3, keep_order: bool) -> void:
		_emit(a, b, c, ua, ub, uc, color, uv2, inside, keep_order)
		_emit(a, c, d, ua, uc, ud, color, uv2, inside, keep_order)

	func tri(a: Vector3, b: Vector3, c: Vector3, color: Color, uv2: Vector2, inside: Vector3, keep_order: bool, uv: Vector2 = Vector2.ZERO) -> void:
		_emit(a, b, c, uv, uv, uv, color, uv2, inside, false)

	func _emit(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, color: Color, uv2: Vector2, inside: Vector3, keep_order: bool) -> void:
		var n := (b - a).cross(c - a)
		if n.length() < 0.00001:
			return
		var centroid := (a + b + c) / 3.0
		if not keep_order and n.dot(centroid - inside) > 0.0:
			var t := b
			b = c
			c = t
			var tu := ub
			ub = uc
			uc = tu
			n = -n
		var out := -n.normalized()  # clockwise front faces: the geometric normal points inward
		for pair in [[a, ua], [b, ub], [c, uc]]:
			var v: Vector3 = pair[0]
			verts.append(v)
			normals.append(out)
			colors.append(color)
			uvs.append(pair[1])
			uv2s.append(uv2)
			var r := (v - hull_center).normalized()
			smooth.append_array([r.x, r.y, r.z, 0.0])

	## Lifts the vertices from index `from` on by `dy` (a building's base, once its shape is built).
	func raise(from: int, dy: float) -> void:
		for i in range(from, verts.size()):
			verts[i].y += dy

	func is_empty() -> bool:
		return verts.is_empty()

	func add_to(mesh: ArrayMesh) -> void:
		if verts.is_empty():
			return
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_CUSTOM0] = smooth
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
