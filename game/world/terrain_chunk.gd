class_name TerrainChunk
extends RefCounted
## Packed-array terrain meshes. A chunk is a block of the height grid sampled every `step` nodes;
## at step 1 each cell is cut into the exact two triangles HeightField.CELL_TRIANGLES describes,
## so the picture and the bike agree. Chunks of different detail meet at a skirt that hangs below
## their edge, so no crack shows. Color is not baked: the terrain shader paints from data. The
## apron is a coarse, graded ground outside the data box that fades into the haze.

const SKIRT_M := 6.0
const APRON_REACH_M := 3200.0
const APRON_FALL := 0.65
const APRON_BLEND_M := 500.0

static var _index_cache := {}


static func build_mesh(hf: HeightField, col0: int, row0: int, cells_x: int, cells_z: int, step: int = 1) -> ArrayMesh:
	return to_mesh(build_arrays(hf, col0, row0, cells_x, cells_z, step))


static func to_mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The chunk's surface arrays (no resource made, so a worker thread may build them). `cut`, if
## given, is called (x, z, y) per vertex and returns a Vector3 of three measures of a cut (the
## ground at a tunnel mouth): the ground is cut where all three are negative. Triangles are split
## along where each measure crosses zero, so the ground ends on the cut's own lines, not at whole
## cells.
static func build_arrays(hf: HeightField, col0: int, row0: int, cells_x: int, cells_z: int, step: int = 1, cut: Callable = Callable()) -> Array:
	var nx := cells_x / step + 1
	var nz := cells_z / step + 1
	var skirt_n := 2 * (nx + nz) - 4  # the edge ring: each corner once
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(nx * nz + skirt_n)
	normals.resize(nx * nz + skirt_n)
	var cols := hf.cols
	var rows := hf.rows
	var heights := hf.heights
	var inv := 1.0 / (2.0 * step * hf.spacing)
	for j in nz:
		var row := row0 + j * step
		var r_up := clampi(row - step, 0, rows - 1) * cols
		var r_dn := clampi(row + step, 0, rows - 1) * cols
		var r_mid := clampi(row, 0, rows - 1) * cols
		var z := hf.z0 + row * hf.spacing
		for i in nx:
			var col := col0 + i * step
			var c_l := clampi(col - step, 0, cols - 1)
			var c_r := clampi(col + step, 0, cols - 1)
			var c_m := clampi(col, 0, cols - 1)
			var k := j * nx + i
			verts[k] = Vector3(hf.x0 + col * hf.spacing, heights[r_mid + c_m], z)
			normals[k] = Vector3(-(heights[r_mid + c_r] - heights[r_mid + c_l]) * inv, 1.0, -(heights[r_dn + c_m] - heights[r_up + c_m]) * inv).normalized()
	var s := nx * nz
	var edge: Array[int] = []
	for i in nx:
		edge.append(i)
	for j in range(1, nz):
		edge.append(j * nx + nx - 1)
	for i in range(nx - 2, -1, -1):
		edge.append((nz - 1) * nx + i)
	for j in range(nz - 2, 0, -1):
		edge.append(j * nx)
	for e in edge.size():
		var v := verts[edge[e]]
		verts[s + e] = Vector3(v.x, v.y - SKIRT_M, v.z)
		normals[s + e] = normals[edge[e]]
	var indices := _indices(nx, nz, edge.size())
	if cut.is_valid():
		indices = _clipped(indices, verts, normals, cut)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## The triangles with the cut away: each is split along the zero line of each measure in turn and
## the pieces where all three are negative are dropped; new vertices are appended to verts and
## normals (interpolated along the split edges, shared by the triangles on both sides). Winding is kept.
static func _clipped(indices: PackedInt32Array, verts: PackedVector3Array, normals: PackedVector3Array, cut: Callable) -> PackedInt32Array:
	var m: Array[Vector3] = []
	var any := false
	for k in verts.size():
		var v := verts[k]
		var f: Vector3 = cut.call(v.x, v.z, v.y)
		m.append(f)
		any = any or (f.x < 0.0 and f.y < 0.0 and f.z < 0.0)
	if not any:
		return indices
	var out := PackedInt32Array()
	var split := {}  # [a, b, measure] -> index of the vertex made on that edge
	for k in range(0, indices.size(), 3):
		var a := m[indices[k]]
		var b := m[indices[k + 1]]
		var d := m[indices[k + 2]]
		if minf(minf(a.x, b.x), d.x) >= 0.0 or minf(minf(a.y, b.y), d.y) >= 0.0 or minf(minf(a.z, b.z), d.z) >= 0.0:
			out.append_array([indices[k], indices[k + 1], indices[k + 2]])  # wholly outside one face of the cut
			continue
		var pieces: Array = [[indices[k], indices[k + 1], indices[k + 2]]]
		for c in 3:
			var next: Array = []
			for poly: Array in pieces:
				next.append_array(_split(poly, c, m, verts, normals, split))
			pieces = next
		for poly: Array in pieces:
			var mid := Vector3.ZERO
			for i: int in poly:
				mid += m[i]
			mid /= poly.size()
			if mid.x < 0.0 and mid.y < 0.0 and mid.z < 0.0:
				continue
			for i in range(1, poly.size() - 1):
				out.append_array([poly[0], poly[i], poly[i + 1]])
	return out


## A convex polygon split along measure c's zero line: the parts on each side (one if it does not cross).
static func _split(poly: Array, c: int, m: Array[Vector3], verts: PackedVector3Array, normals: PackedVector3Array, split: Dictionary) -> Array:
	var neg: Array[int] = []
	var pos: Array[int] = []
	for e in poly.size():
		var a: int = poly[e]
		var b: int = poly[(e + 1) % poly.size()]
		if m[a][c] < 0.0:
			neg.append(a)
		else:
			pos.append(a)
		if (m[a][c] < 0.0) != (m[b][c] < 0.0):
			var v := _on_cut(a, b, c, m, verts, normals, split)
			neg.append(v)
			pos.append(v)
	var out := []
	for part in [neg, pos]:
		if part.size() >= 3:
			out.append(part)
	return out


## The vertex where edge a-b crosses measure c's zero line, made once per edge and measure.
static func _on_cut(a: int, b: int, c: int, m: Array[Vector3], verts: PackedVector3Array, normals: PackedVector3Array, split: Dictionary) -> int:
	var key := Vector3i(mini(a, b), maxi(a, b), c)
	if split.has(key):
		return split[key]
	var t: float = m[a][c] / (m[a][c] - m[b][c])
	verts.append(verts[a].lerp(verts[b], t))
	normals.append(normals[a].lerp(normals[b], t).normalized())
	m.append(m[a].lerp(m[b], t))
	split[key] = verts.size() - 1
	return verts.size() - 1


## One mesh from several chunk meshes (vertices, normals, triangles), so a block of chunks is one draw.
static func merge(meshes: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for mesh in meshes:
		var arrays: Array = (mesh as ArrayMesh).surface_get_arrays(0)
		var base := verts.size()
		var part: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var shifted := PackedInt32Array()
		shifted.resize(part.size())
		for k in part.size():
			shifted[k] = part[k] + base
		verts.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		indices.append_array(shifted)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_INDEX] = indices
	var merged := ArrayMesh.new()
	merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return merged


static func _indices(nx: int, nz: int, edge_n: int) -> PackedInt32Array:
	var key := nx * 10000 + nz
	if _index_cache.has(key):
		return _index_cache[key]
	var out := PackedInt32Array()
	out.resize((nx - 1) * (nz - 1) * 6 + edge_n * 6)
	var w := 0
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			var c := a + nx + 1
			out[w] = a
			out[w + 1] = a + 1
			out[w + 2] = c
			out[w + 3] = a
			out[w + 4] = c
			out[w + 5] = a + nx
			w += 6
	var s := nx * nz
	var edge: Array[int] = []
	for i in nx:
		edge.append(i)
	for j in range(1, nz):
		edge.append(j * nx + nx - 1)
	for i in range(nx - 2, -1, -1):
		edge.append((nz - 1) * nx + i)
	for j in range(nz - 2, 0, -1):
		edge.append(j * nx)
	for e in edge_n:
		var top0: int = edge[e]
		var top1: int = edge[(e + 1) % edge_n]
		var bot0 := s + e
		var bot1 := s + (e + 1) % edge_n
		# the edge ring runs clockwise seen from above, so this order faces outward
		out[w] = top0
		out[w + 1] = bot1
		out[w + 2] = top1
		out[w + 3] = top0
		out[w + 4] = bot0
		out[w + 5] = bot1
		w += 6
	_index_cache[key] = out
	return out


## Graded ground east and south of the data box (north and west are open sea). vertex color red falls from 1 (the box's own
## ground) to 0 (hazy urban) over APRON_BLEND_M. Heights hold the box's edge height and sink toward the horizon.
static func build_apron(hf: HeightField) -> ArrayMesh:
	var xe := hf.x0 + (hf.cols - 1) * hf.spacing
	var ze := hf.z0 + (hf.rows - 1) * hf.spacing
	var out_d: Array[float] = [0.0]
	var d := 12.0
	while out_d[out_d.size() - 1] < APRON_REACH_M:
		out_d.append(out_d[out_d.size() - 1] + d)
		d *= 1.22
	var edge_x: Array[float] = []
	var x := hf.x0
	while x < xe:
		edge_x.append(x)
		x += 12.0
	var edge_z: Array[float] = []
	var z := hf.z0
	while z < ze:
		edge_z.append(z)
		z += 12.0
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	# east slab: x runs outward from xe; z spans the box then continues south
	var zs: Array[float] = edge_z.duplicate()
	for k in out_d:
		zs.append(ze + k)
	_slab(hf, verts, indices, true, xe, out_d, zs)
	# south slab: z runs outward from ze; x spans the box west to east
	var xs: Array[float] = edge_x.duplicate()
	xs.append(xe)
	_slab(hf, verts, indices, false, ze, out_d, xs)
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var colors := PackedColorArray()
	colors.resize(verts.size())
	for k in verts.size():
		var v := verts[k]
		var dist := Vector2(maxf(maxf(hf.x0 - v.x, v.x - (hf.x0 + (hf.cols - 1) * hf.spacing)), 0.0), maxf(maxf(hf.z0 - v.z, v.z - (hf.z0 + (hf.rows - 1) * hf.spacing)), 0.0)).length()
		var r := 1.0 - smoothstep(0.0, APRON_BLEND_M, dist)  # white = still the box's own ground
		colors[k] = Color(r, 0, 0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _slab(hf: HeightField, verts: PackedVector3Array, indices: PackedInt32Array, east: bool, edge: float, outward: Array[float], along: Array[float]) -> void:
	var base := verts.size()
	var xmax := hf.x0 + (hf.cols - 1) * hf.spacing
	var zmax := hf.z0 + (hf.rows - 1) * hf.spacing
	for a in along:
		for o in outward:
			var px := edge + o if east else a
			var pz := a if east else edge + o
			var dist := Vector2(maxf(maxf(hf.x0 - px, px - xmax), 0.0), maxf(maxf(hf.z0 - pz, pz - zmax), 0.0)).length()
			var h := hf.height_at(clampf(px, hf.x0, xmax), clampf(pz, hf.z0, zmax))
			h *= 1.0 - APRON_FALL * smoothstep(0.0, APRON_REACH_M, dist)
			verts.append(Vector3(px, h, pz))
	var n_out := outward.size()
	for i in along.size() - 1:
		for j in n_out - 1:
			var a0 := base + i * n_out + j
			var a1 := a0 + 1
			var b0 := a0 + n_out
			var b1 := b0 + 1
			if east:
				indices.append_array([a0, a1, b1, a0, b1, b0])
			else:
				indices.append_array([a0, b1, a1, a0, b0, b1])
