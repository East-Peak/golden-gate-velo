class_name LookWorld
extends RefCounted
## Procedural test content: rolling island terrain, road, buildings, trees, bike and rider.
## Everything is built from code so the spike has no binary assets.

const HALF := 500.0
const CELL := 5.0

const GRASS_A := Color(0.36, 0.55, 0.26)
const GRASS_B := Color(0.50, 0.64, 0.30)
const GOLD := Color(0.78, 0.66, 0.38)
const SAND := Color(0.86, 0.78, 0.60)
const ROAD := Color(0.30, 0.31, 0.34)
const LINE := Color(0.92, 0.80, 0.38)
const PASTELS: Array[Color] = [
	Color(0.90, 0.86, 0.78), Color(0.86, 0.78, 0.68), Color(0.78, 0.82, 0.80),
	Color(0.80, 0.84, 0.90), Color(0.92, 0.90, 0.86), Color(0.84, 0.72, 0.64),
	Color(0.94, 0.88, 0.74), Color(0.72, 0.78, 0.84),
]
const ROOFS: Array[Color] = [Color(0.74, 0.42, 0.32), Color(0.52, 0.56, 0.62), Color(0.62, 0.50, 0.42)]


static func height(x: float, z: float) -> float:
	var h := 27.0
	h += 13.0 * sin(x * 0.011) * cos(z * 0.013)
	h += 7.0 * sin(x * 0.027 + 1.3) * sin(z * 0.023)
	h += 2.5 * sin(x * 0.07 + z * 0.05)
	h -= 48.0 * smoothstep(90.0, 230.0, x)  # coast on the east side
	var r := Vector2(x, z).length()
	h -= 70.0 * smoothstep(330.0, 480.0, r)  # island edge
	return h


static func road_point(t: float) -> Vector3:
	var x := -380.0 + 520.0 * t
	var z := 70.0 * sin(t * 5.0) - 30.0
	return Vector3(x, height(x, z), z)


static func terrain_color(x: float, z: float, h: float) -> Color:
	var n := sin(x * 0.045) * sin(z * 0.04) + 0.5 * sin(x * 0.11 + z * 0.09)
	var grass := GRASS_A.lerp(GRASS_B, smoothstep(-0.2, 0.2, n))
	grass = grass.lerp(GOLD, smoothstep(31.0, 41.0, h + 6.0 * n))
	return grass.lerp(SAND, 1.0 - smoothstep(1.5, 3.5, h))


static func terrain_mesh() -> ArrayMesh:
	var n := int(2.0 * HALF / CELL)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in range(n + 1):
		for i in range(n + 1):
			var x := -HALF + i * CELL
			var z := -HALF + j * CELL
			var h := height(x, z)
			verts.append(Vector3(x, h, z))
			var dx := height(x + 1.0, z) - height(x - 1.0, z)
			var dz := height(x, z + 1.0) - height(x, z - 1.0)
			norms.append(Vector3(-dx, 2.0, -dz).normalized())
			cols.append(terrain_color(x, z, h))
	for j in range(n):
		for i in range(n):
			var a := j * (n + 1) + i
			var b := a + 1
			var c := a + n + 1
			var d := c + 1
			idx.append_array([a, b, c, b, d, c])
	return _arrays_mesh(verts, norms, cols, idx)


static func road_meshes() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var steps := 175
	for s in range(steps + 1):
		var t := 0.75 * s / steps
		var p := road_point(t)
		var tan := (road_point(t + 0.001) - p).normalized()
		var side := Vector3(-tan.z, 0.0, tan.x).normalized()
		for k in [-1.0, 1.0]:
			verts.append(p + side * 3.6 * k + Vector3.UP * 0.3)
			norms.append(Vector3.UP)
			cols.append(ROAD)
		if s > 0:
			var a := (s - 1) * 2
			idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
	# Dashed center line: short quads every 7 m of road.
	var dash_start := verts.size()
	var total := 0.75 * 520.0 * 1.6
	var m := int(total / 7.0)
	for q in range(m):
		var t0 := 0.75 * float(q) / m
		var t1 := t0 + 0.75 * 3.0 / total
		var p0 := road_point(t0)
		var p1 := road_point(t1)
		var side0 := Vector3(-(p1 - p0).z, 0.0, (p1 - p0).x).normalized() * 0.16
		var base := verts.size()
		for pp in [p0 - side0, p0 + side0, p1 - side0, p1 + side0]:
			verts.append(pp + Vector3.UP * 0.36)
			norms.append(Vector3.UP)
			cols.append(LINE)
		idx.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3])
	return _arrays_mesh(verts, norms, cols, idx)


static func _arrays_mesh(verts: PackedVector3Array, norms: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Hard-edged buildings. CUSTOM0.xyz holds a smoothed (radial) normal for the outline hull.
static func buildings_mesh(rng: RandomNumberGenerator, town_center: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < 40 and tries < 4000:
		tries += 1
		var in_town := placed.size() < 26
		var c: Vector2
		if in_town:
			c = Vector2(town_center.x, town_center.z) + Vector2(rng.randf_range(-70.0, 70.0), rng.randf_range(-60.0, 60.0))
		else:
			c = Vector2(rng.randf_range(-300.0, 140.0), rng.randf_range(-300.0, 300.0))
		var ground := height(c.x, c.y)
		if ground < 4.0 or _near_road(c, 11.0):
			continue
		var ok := true
		for o in placed:
			if o.distance_to(c) < 20.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(c)
		var size := Vector3(rng.randf_range(8.0, 18.0), rng.randf_range(6.0, 28.0) if in_town else rng.randf_range(5.0, 14.0), rng.randf_range(8.0, 16.0))
		var wall: Color = PASTELS[rng.randi() % PASTELS.size()]
		var roof: Color = ROOFS[rng.randi() % ROOFS.size()]
		var pitched := rng.randf() < 0.45
		_add_building(st, Vector3(c.x, ground - 3.0, c.y), size, wall, roof, pitched)
	return st.commit()


static func _near_road(p: Vector2, margin: float) -> bool:
	for s in range(0, 176, 2):
		var rp := road_point(0.75 * s / 175.0)
		if Vector2(rp.x, rp.z).distance_to(p) < margin:
			return true
	return false


static func _add_building(st: SurfaceTool, base: Vector3, size: Vector3, wall: Color, roof: Color, pitched: bool) -> void:
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var y0 := base.y
	var y1 := base.y + size.y + 3.0
	var center := base + Vector3(0.0, (size.y + 3.0) * 0.5, 0.0)
	var c := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	for i in 4:
		var a: Vector3 = c[i] + Vector3(base.x, y0, base.z)
		var b: Vector3 = c[(i + 1) % 4] + Vector3(base.x, y0, base.z)
		var n := Vector3.UP.cross(b - a).normalized()
		# Wall is one quad; darker base band painted with vertex colors.
		var a1 := a + Vector3(0, y1 - y0, 0)
		var b1 := b + Vector3(0, y1 - y0, 0)
		_quad(st, center, [a, b, b1, a1], n, [wall, wall, wall, wall])
	if pitched:
		var ridge := 3.0 + minf(hx, hz) * 0.7
		var r0 := Vector3(base.x - hx, y1 + ridge, base.z)
		var r1 := Vector3(base.x + hx, y1 + ridge, base.z)
		var p := [Vector3(base.x - hx, y1, base.z - hz), Vector3(base.x + hx, y1, base.z - hz),
			Vector3(base.x + hx, y1, base.z + hz), Vector3(base.x - hx, y1, base.z + hz)]
		var n_front := Vector3(0.0, hz, -ridge).normalized()
		var n_back := Vector3(0.0, hz, ridge).normalized()
		_quad(st, center, [p[0], p[1], r1, r0], n_front, [roof, roof, roof, roof])
		_quad(st, center, [p[2], p[3], r0, r1], n_back, [roof, roof, roof, roof])
		_tri(st, center, [p[3], p[0], r0], Vector3.LEFT, wall)
		_tri(st, center, [p[1], p[2], r1], Vector3.RIGHT, wall)
	else:
		var top := [Vector3(base.x - hx, y1, base.z - hz), Vector3(base.x + hx, y1, base.z - hz),
			Vector3(base.x + hx, y1, base.z + hz), Vector3(base.x - hx, y1, base.z + hz)]
		_quad(st, center, [top[0], top[1], top[2], top[3]], Vector3.UP, [roof, roof, roof, roof])


static func _vert(st: SurfaceTool, center: Vector3, p: Vector3, n: Vector3, col: Color) -> void:
	var sm := (p - center).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.set_custom(0, Color(sm.x, sm.y, sm.z, 0.0))
	st.add_vertex(p)


static func _quad(st: SurfaceTool, center: Vector3, q: Array, n: Vector3, cols: Array) -> void:
	# Godot front faces wind clockwise as seen from outside.
	for k in [0, 1, 2, 0, 2, 3]:
		_vert(st, center, q[k], n, cols[k])


static func _tri(st: SurfaceTool, center: Vector3, t: Array, n: Vector3, col: Color) -> void:
	for k in [0, 1, 2]:
		_vert(st, center, t[k], n, col)


## Trees as two MultiMeshes (trunks, canopies) that share one toon material.
static func trees(rng: RandomNumberGenerator, count: int, trunk_mat: Material, canopy_mat: Material) -> Array[MultiMeshInstance3D]:
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.25
	trunk_mesh.bottom_radius = 0.35
	trunk_mesh.height = 2.4
	trunk_mesh.radial_segments = 6
	trunk_mesh.rings = 1
	var canopy_mesh := SphereMesh.new()
	canopy_mesh.radius = 2.6
	canopy_mesh.height = 6.4
	canopy_mesh.radial_segments = 14
	canopy_mesh.rings = 8
	var spots: Array[Vector3] = []
	var guard := 0
	while spots.size() < count and guard < 20000:
		guard += 1
		var x := rng.randf_range(-320.0, 200.0)
		var z := rng.randf_range(-320.0, 320.0)
		var h := height(x, z)
		if h < 4.0 or _near_road(Vector2(x, z), 8.0):
			continue
		if rng.randf() < smoothstep(24.0, 34.0, h):
			continue
		spots.append(Vector3(x, h, z))
	var mm_t := MultiMesh.new()
	mm_t.transform_format = MultiMesh.TRANSFORM_3D
	mm_t.mesh = trunk_mesh
	mm_t.instance_count = spots.size()
	var mm_c := MultiMesh.new()
	mm_c.transform_format = MultiMesh.TRANSFORM_3D
	mm_c.use_colors = true
	mm_c.mesh = canopy_mesh
	mm_c.instance_count = spots.size()
	var greens := [Color(0.30, 0.52, 0.28), Color(0.40, 0.60, 0.30), Color(0.26, 0.46, 0.30), Color(0.74, 0.60, 0.26)]
	for i in spots.size():
		var s := rng.randf_range(0.8, 1.7)
		var yaw := rng.randf() * TAU
		var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s))
		mm_t.set_instance_transform(i, Transform3D(b, spots[i] + Vector3(0, 1.2 * s, 0)))
		mm_c.set_instance_transform(i, Transform3D(b, spots[i] + Vector3(0, (2.4 + 2.4) * s, 0)))
		var gc: Color = greens[rng.randi() % greens.size()] if rng.randf() > 0.15 else greens[3]
		mm_c.set_instance_color(i, gc)
	var a := MultiMeshInstance3D.new()
	a.multimesh = mm_t
	a.material_override = trunk_mat
	var b2 := MultiMeshInstance3D.new()
	b2.multimesh = mm_c
	b2.material_override = canopy_mat
	return [a, b2]


## Rider on a road bike, about 1.8 m tall, facing -Z with the rear wheel at +Z. Thin tubes on purpose.
static func bike(frame_mat: Material, rider_mat: Material, skin_mat: Material, tire_mat: Material) -> Node3D:
	var root := Node3D.new()
	var fr := _frame_points()
	for pair in [["bb", "seat"], ["bb", "head_lo"], ["seat", "head_up"], ["head_up", "head_lo"],
			["seat", "rear"], ["bb", "rear"], ["head_lo", "front"], ["head_up", "stem"]]:
		root.add_child(_tube(fr[pair[0]], fr[pair[1]], 0.016, frame_mat))
	root.add_child(_tube(Vector3(-0.21, 0.9, -0.5), Vector3(0.21, 0.9, -0.5), 0.011, frame_mat))
	root.add_child(_tube(fr["stem"], Vector3(0, 0.9, -0.5), 0.011, frame_mat))
	root.add_child(_tube(fr["seat"], fr["seat"] + Vector3(0, 0.07, 0.02), 0.012, frame_mat))
	for wz in [fr["rear"], fr["front"]]:
		var wheel := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.32
		torus.outer_radius = 0.35
		torus.rings = 40
		torus.ring_segments = 6
		wheel.mesh = torus
		wheel.material_override = tire_mat
		wheel.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), wz)
		root.add_child(wheel)
		for k in 4:  # thin spokes, the hardest case for outlines
			var ang := k * PI / 4.0
			var d := Vector3(0, cos(ang), sin(ang)) * 0.33
			root.add_child(_tube(wz - d, wz + d, 0.0035, frame_mat))
	# rider
	var hip := Vector3(0, 0.96, 0.30)
	var shoulder := Vector3(0, 1.28, -0.12)
	root.add_child(_capsule(hip, shoulder, 0.105, rider_mat))
	root.add_child(_sphere(Vector3(0, 1.43, -0.26), 0.092, skin_mat))
	root.add_child(_capsule(Vector3(0, 1.47, -0.26), Vector3(0, 1.49, -0.24), 0.10, rider_mat))  # helmet
	for sx in [-1.0, 1.0]:
		var hand := Vector3(0.2 * sx, 0.92, -0.5)
		var elbow := Vector3(0.22 * sx, 1.08, -0.26)
		root.add_child(_capsule(shoulder + Vector3(0.18 * sx, 0, 0), elbow, 0.04, skin_mat))
		root.add_child(_capsule(elbow, hand, 0.035, skin_mat))
		var hip_s := hip + Vector3(0.09 * sx, 0, 0)
		var knee := Vector3(0.11 * sx, 0.78 if sx > 0 else 0.66, -0.02 if sx > 0 else 0.18)
		var foot := Vector3(0.11 * sx, 0.18 if sx > 0 else 0.40, 0.14 if sx > 0 else 0.02)
		root.add_child(_capsule(hip_s, knee, 0.065, rider_mat))
		root.add_child(_capsule(knee, foot, 0.045, skin_mat))
	return root


static func _frame_points() -> Dictionary:
	return {
		"bb": Vector3(0, 0.30, 0.12), "seat": Vector3(0, 0.80, 0.26), "head_up": Vector3(0, 0.80, -0.40),
		"head_lo": Vector3(0, 0.66, -0.44), "rear": Vector3(0, 0.34, 0.50), "front": Vector3(0, 0.34, -0.62),
		"stem": Vector3(0, 0.86, -0.44),
	}


static func _tube(a: Vector3, b: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = a.distance_to(b)
	m.radial_segments = 6
	m.rings = 1
	return _oriented(m, a, b, mat)


static func _capsule(a: Vector3, b: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = maxf(a.distance_to(b) + radius * 2.0, radius * 2.0 + 0.001)
	m.radial_segments = 10
	m.rings = 4
	return _oriented(m, a, b, mat)


static func _sphere(c: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 12
	m.rings = 6
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = c
	return mi


static func _oriented(mesh: Mesh, a: Vector3, b: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	var up := (b - a).normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	mi.transform = Transform3D(Basis(x, up, z), (a + b) * 0.5)
	return mi


## Sea: vertex colors fade from turquoise shallows to deep blue by terrain depth, plus a
## huge deep-blue skirt so the horizon is water in every direction.
static func sea_mesh() -> ArrayMesh:
	var half := 700.0
	var cell := 10.0
	var skirt := 30000.0
	var n := int(2.0 * half / cell)
	var shallow := Color(0.22, 0.74, 0.72)
	var deep := Color(0.06, 0.38, 0.64)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for j in range(n + 1):
		for i in range(n + 1):
			var x := -half + i * cell
			var z := -half + j * cell
			verts.append(Vector3(x, 0.0, z))
			norms.append(Vector3.UP)
			cols.append(shallow.lerp(deep, smoothstep(0.0, 30.0, -height(x, z))))
	for j in range(n):
		for i in range(n):
			var a := j * (n + 1) + i
			idx.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Deep-water skirt out to the horizon, slightly lower to avoid z-fighting. Compatibility
	# computes fog per vertex, so the skirt needs many vertices (geometric spacing), not 4.
	var ticks: Array[float] = []
	for v in [700.0, 1000.0, 1500.0, 2200.0, 3200.0, 5000.0, 8000.0, 14000.0, 30000.0]:
		ticks.append(-v)
	ticks.append(0.0)
	for v in [700.0, 1000.0, 1500.0, 2200.0, 3200.0, 5000.0, 8000.0, 14000.0, 30000.0]:
		ticks.append(v)
	ticks.sort()
	var sv := PackedVector3Array()
	var sn := PackedVector3Array()
	var sc := PackedColorArray()
	var si := PackedInt32Array()
	var m := ticks.size()
	for j in m:
		for i in m:
			sv.append(Vector3(ticks[i], -0.05, ticks[j]))
			sn.append(Vector3.UP)
			sc.append(deep)
	for j in m - 1:
		for i in m - 1:
			var q := j * m + i
			si.append_array([q, q + 1, q + m, q + 1, q + m + 1, q + m])
	var sa := []
	sa.resize(Mesh.ARRAY_MAX)
	sa[Mesh.ARRAY_VERTEX] = sv
	sa[Mesh.ARRAY_NORMAL] = sn
	sa[Mesh.ARRAY_COLOR] = sc
	sa[Mesh.ARRAY_INDEX] = si
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sa)
	return mesh