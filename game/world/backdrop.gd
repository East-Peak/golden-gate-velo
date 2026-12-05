class_name Backdrop
extends RefCounted
## Distant silhouettes that live in the haze: the Marin Headlands behind the bridge, Alcatraz and
## the downtown skyline to the east. Procedural low-poly, fogged to near the sky color. Real
## landmarks come in a later phase; this only closes the horizon.

const HEADLAND_ORIGIN := Vector2(-8200.0, -9000.0)
const HEADLAND_SIZE := Vector2(10500.0, 6800.0)
const HEADLAND_CELL := 160.0
const GRASS := Color(0.34, 0.40, 0.24)
const DARK := Color(0.16, 0.24, 0.16)


static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "Backdrop"
	var geo := GeoLocal.new(37.7995, -122.466)
	_add(root, _headlands(), "Headlands")
	_add(root, _alcatraz(geo.to_local(37.8267, -122.4230)), "Alcatraz")
	_add(root, _skyline(geo.to_local(37.7952, -122.4028)), "Skyline")
	return root


static func _add(root: Node3D, mesh: ArrayMesh, label: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = Look.vertex_color_material(Look.EXAG_NONE, false, false)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## North shore of the Golden Gate: land rises north of a shoreline running west-south-west.
static func _headlands() -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.0007
	noise.fractal_octaves = 4
	var nx := int(HEADLAND_SIZE.x / HEADLAND_CELL) + 1
	var nz := int(HEADLAND_SIZE.y / HEADLAND_CELL) + 1
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for j in nz:
		for i in nx:
			var x := HEADLAND_ORIGIN.x + i * HEADLAND_CELL
			var z := HEADLAND_ORIGIN.y + j * HEADLAND_CELL
			var coast := -3000.0 - 0.27 * (x + 1160.0)
			var inland := clampf((coast - z) / 1800.0, 0.0, 1.0)
			var ridge := 0.55 + 0.45 * (noise.get_noise_2d(x, z) * 0.5 + 0.5) * 2.0
			var h := pow(inland, 0.75) * 330.0 * ridge - 6.0
			if x > -2300.0 and x < 500.0:
				h *= 0.7  # the gap behind the bridge is lower: Sausalito and Richardson Bay
			h = maxf(h, -6.0)
			verts.append(Vector3(x, h, z))
			var t := clampf(h / 260.0, 0.0, 1.0)
			colors.append(DARK.lerp(GRASS, t) * (0.9 + 0.2 * noise.get_noise_2d(x * 3.0, z * 3.0)))
	return _grid_mesh(verts, colors, nx, nz)


static func _grid_mesh(verts: PackedVector3Array, colors: PackedColorArray, nx: int, nz: int) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	for j in range(1, nz - 1):
		for i in range(1, nx - 1):
			var dx := verts[j * nx + i + 1].y - verts[j * nx + i - 1].y
			var dz := verts[(j + 1) * nx + i].y - verts[(j - 1) * nx + i].y
			normals[j * nx + i] = Vector3(-dx / (2.0 * HEADLAND_CELL), 1.0, -dz / (2.0 * HEADLAND_CELL)).normalized()
	var idx := PackedInt32Array()
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx.append_array([a, a + 1, a + nx + 1, a, a + nx + 1, a + nx])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _alcatraz(at: Vector2) -> ArrayMesh:
	var n := 18
	var nx := n + 1
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for j in nx:
		for i in nx:
			var u := (i / float(n) - 0.5) * 2.0
			var v := (j / float(n) - 0.5) * 2.0
			var r := sqrt(u * u + v * v)
			var h := maxf(0.0, 1.0 - r * r) * 42.0 - 4.0 * (1.0 if r >= 1.0 else 0.0)
			verts.append(Vector3(at.x + u * 280.0, maxf(h, -3.0), at.y + v * 170.0))
			colors.append(Color(0.45, 0.42, 0.36) if h > 3.0 else Color(0.2, 0.3, 0.3))
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var idx := PackedInt32Array()
	for j in n:
		for i in n:
			var a := j * nx + i
			idx.append_array([a, a + 1, a + nx + 1, a, a + nx + 1, a + nx])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var soup := BoxSoup.new()
	soup.box(Vector3(at.x, 44.0, at.y), Vector3.RIGHT, Vector3(110.0, 14.0, 40.0), Vector3.BACK, Color(0.7, 0.68, 0.62))
	var box_mesh := soup.to_mesh()
	# one surface per mesh would need a second material; fold the building into the island mesh
	return _merge(mesh, box_mesh)


static func _merge(a: ArrayMesh, b: ArrayMesh) -> ArrayMesh:
	var arrays_a := a.surface_get_arrays(0)
	var arrays_b := b.surface_get_arrays(0)
	var out := ArrayMesh.new()
	var verts: PackedVector3Array = arrays_a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays_a[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays_a[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = arrays_a[Mesh.ARRAY_INDEX]
	var base := verts.size()
	verts.append_array(arrays_b[Mesh.ARRAY_VERTEX])
	normals.append_array(arrays_b[Mesh.ARRAY_NORMAL])
	colors.append_array(arrays_b[Mesh.ARRAY_COLOR])
	for k in verts.size() - base:
		idx.append(base + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## Downtown San Francisco: a cluster of towers with a pyramid-ish tallest, around `center`.
static func _skyline(center: Vector2) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var soup := BoxSoup.new()
	for i in 90:
		var p := center + Vector2(rng.randfn(300.0, 700.0), rng.randfn(300.0, 450.0))
		var core := 1.0 - clampf(p.distance_to(center + Vector2(250, 350)) / 1100.0, 0.0, 1.0)
		var h := 30.0 + core * core * rng.randf_range(60.0, 230.0)
		var w := rng.randf_range(30.0, 70.0)
		var c := Color(0.62, 0.64, 0.68).lerp(Color(0.75, 0.70, 0.62), rng.randf())
		soup.box(Vector3(p.x, h * 0.5, p.y), Vector3.RIGHT, Vector3(w, h, w * rng.randf_range(0.8, 1.4)), Vector3.BACK, c)
	soup.box(Vector3(center.x, 130.0, center.y), Vector3.RIGHT, Vector3(40.0, 260.0, 40.0), Vector3.BACK, Color(0.84, 0.82, 0.78))
	return soup.to_mesh()
