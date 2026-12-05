class_name BuildingMesh
extends RefCounted
## One building: a footprint extruded to its height, in local space with y = 0 at the base.
## Walls run a few meters below the base so a sloping site never shows a gap. Heights are real;
## the world places the base (and exaggerates only the base's height above sea level).

const SKIRT_M := 3.0
const WALL := Color(0.80, 0.76, 0.68)
const ROOF := Color(0.45, 0.30, 0.26)


## {mesh: ArrayMesh, faces: PackedVector3Array (triangle list for a collision shape)}
static func build(footprint: Array, height: float) -> Dictionary:
	var pts := PackedVector2Array()
	for p in footprint:
		pts.append(Vector2(p[0], p[1]))
	if _signed_area(pts) < 0.0:
		pts.reverse()
	var faces := PackedVector3Array()
	var wall_verts := PackedVector3Array()
	var roof_verts := PackedVector3Array()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var a_top := Vector3(a.x, height, a.y)
		var a_bot := Vector3(a.x, -SKIRT_M, a.y)
		var b_top := Vector3(b.x, height, b.y)
		var b_bot := Vector3(b.x, -SKIRT_M, b.y)
		wall_verts.append_array([a_top, a_bot, b_bot, a_top, b_bot, b_top])
	var tri := Geometry2D.triangulate_polygon(pts)
	for k in range(0, tri.size(), 3):
		var p0 := pts[tri[k]]
		var p1 := pts[tri[k + 1]]
		var p2 := pts[tri[k + 2]]
		if (p1 - p0).cross(p2 - p0) < 0.0:
			var swap := p1
			p1 = p2
			p2 = swap
		roof_verts.append_array([Vector3(p0.x, height, p0.y), Vector3(p1.x, height, p1.y), Vector3(p2.x, height, p2.y)])
	faces.append_array(wall_verts)
	faces.append_array(roof_verts)
	var mesh := ArrayMesh.new()
	_add_surface(mesh, wall_verts, WALL)
	_add_surface(mesh, roof_verts, ROOF)
	return {"mesh": mesh, "faces": faces}


static func _add_surface(mesh: ArrayMesh, tris: PackedVector3Array, color: Color) -> void:
	if tris.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(tris.size())
	for k in range(0, tris.size(), 3):
		var n := (tris[k + 1] - tris[k]).cross(tris[k + 2] - tris[k]).normalized()
		# front faces wind clockwise from outside, so the geometric normal points inward
		normals[k] = -n
		normals[k + 1] = -n
		normals[k + 2] = -n
	var colors := PackedColorArray()
	colors.resize(tris.size())
	colors.fill(color)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = tris
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


static func _signed_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5
