class_name BoxSoup
extends RefCounted
## Accumulates oriented boxes and beams into one closed-surface mesh: per-face normals for light,
## corner-direction smooth normals in CUSTOM0 for the outline hull. For landmarks and backdrop.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var smooth := PackedFloat32Array()


## A box whose faces follow `x_axis` (lateral), up and `z_axis` (axial), centered at `center`.
func box(center: Vector3, x_axis: Vector3, size: Vector3, z_axis: Vector3, color: Color) -> void:
	var ex := x_axis.normalized() * size.x * 0.5
	var ey := Vector3.UP * size.y * 0.5
	var ez := z_axis.normalized() * size.z * 0.5
	_add_box(center, ex, ey, ez, color)


## A square-section beam between a and b.
func beam(a: Vector3, b: Vector3, thickness: float, color: Color) -> void:
	var u := (b - a)
	var length := u.length()
	if length < 0.001:
		return
	u /= length
	var v := u.cross(Vector3.UP)
	if v.length() < 0.2:
		v = u.cross(Vector3.RIGHT)
	v = v.normalized()
	var w := u.cross(v).normalized()
	_add_box((a + b) * 0.5, v * thickness * 0.5, w * thickness * 0.5, u * length * 0.5, color)


func _add_box(c: Vector3, ex: Vector3, ey: Vector3, ez: Vector3, color: Color) -> void:
	var faces := [
		[ex, ey, ez], [-ex, ey, -ez], [ey, ez, ex], [-ey, ez, -ex], [ez, ex, ey], [-ez, ex, -ey],
	]
	for f in faces:
		var n: Vector3 = f[0].normalized()
		var fc: Vector3 = c + f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var p := [fc - u - v, fc + u - v, fc + u + v, fc - u + v]
		var tri_order := [0, 1, 2, 0, 2, 3]
		if (p[1] - p[0]).cross(p[2] - p[0]).dot(n) > 0.0:
			tri_order = [0, 2, 1, 0, 3, 2]  # clockwise from outside
		for i in tri_order:
			var pt: Vector3 = p[i]
			verts.append(pt)
			normals.append(n)
			colors.append(color)
			var d := (pt - c)
			var corner := Vector3(signf(d.dot(ex)), signf(d.dot(ey)), signf(d.dot(ez)))
			var sn := (ex.normalized() * corner.x + ey.normalized() * corner.y + ez.normalized() * corner.z).normalized()
			smooth.append_array([sn.x, sn.y, sn.z, 0.0])


func to_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_CUSTOM0] = smooth
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh
