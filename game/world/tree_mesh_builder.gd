class_name TreeMeshBuilder
extends RefCounted
## Geometry for one tree model: bark tubes along branch paths and foliage lumps (small displaced
## ellipsoids, flattened into plates or stretched into hanging clumps), plus the two steps that
## finish a model: fit() stretches it to its exact nominal size and to_mesh() packs it.
## Color travels in UV (r, g) and UV2.x (b), never vertex COLOR (the MultiMesh instance color
## would multiply it); UV2.y is 1 on foliage and 0 on bark. Foliage normals lean toward the
## whole crown's ellipsoid so the crown shades as one volume while the lumps make the silhouette;
## CUSTOM0 keeps each part's own smooth normal for the outline hull.
## Front faces wind clockwise seen from outside, as everywhere in this project.

const CROWN_BLEND := 0.55  # how far foliage normals lean toward the crown's ellipsoid
const MID_MIN_DEPTH := 0.3  # a merged lump is at least this deep for its width
const MID_SHADE := 0.86  # merged lumps catch more sun than the masses they replace

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var smooth := PackedVector3Array()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var indices := PackedInt32Array()
## Every foliage mass as {c, r, low, high}, for the merged mid model.
var lumps: Array[Dictionary] = []
## Bark paths kept in the mid model as {a, b, r0, r1, color}.
var stems: Array[Dictionary] = []
var _crown_c := Vector3(0, 1, 0)
var _crown_r := Vector3.ONE
var _mottle := RandomNumberGenerator.new()  # bark color noise, fixed so models are repeatable


func _init() -> void:
	_mottle.seed = 3


## The crown's overall ellipsoid: foliage normals and shading are taken relative to it.
func set_crown(center: Vector3, radii: Vector3) -> void:
	_crown_c = center
	_crown_r = radii


## A tapered tube through `path`, open at both ends, colored per point and mottled a little per
## vertex so a big trunk is not one flat color. `stem` keeps it, as one straight piece, in the mid
## model.
func tube(path: PackedVector3Array, radii: PackedFloat32Array, sides: int, colors: PackedColorArray, stem := false) -> void:
	var base := verts.size()
	var n := path.size()
	var u := Vector3.ZERO
	for i in n:
		var t := (path[mini(i + 1, n - 1)] - path[maxi(i - 1, 0)]).normalized()
		if i == 0:
			u = t.cross(Vector3.FORWARD if absf(t.z) < 0.9 else Vector3.RIGHT).normalized()
		else:
			u = (u - t * u.dot(t)).normalized()  # carried along the path so the tube does not twist
		var w := u.cross(t)
		for s in sides:
			var ang := TAU * s / sides
			var dir := u * cos(ang) + w * sin(ang)
			verts.append(path[i] + dir * radii[i])
			normals.append(dir)
			smooth.append(dir)
			_color(colors[i] * _mottle.randf_range(0.9, 1.07), 0.0)
	for i in n - 1:
		for s in sides:
			var a0 := base + i * sides + s
			var a1 := base + i * sides + (s + 1) % sides
			indices.append_array([a0, a1, a1 + sides, a0, a1 + sides, a0 + sides])
	if stem:
		stems.append({"a": path[0], "b": path[n - 1], "r0": radii[0], "r1": radii[n - 1], "color": colors[n - 1]})


## A foliage lump: an ellipsoid of `rings` latitude rings of `segs` vertices between two poles
## (2 * segs * rings triangles), each vertex pushed in or out by up to `jitter`, turned by `turn`.
## Darker underneath and toward the crown's core, lighter on top and outside, and mottled vertex
## by vertex: leaf-scale detail is in the shading, not in the geometry.
func lump(center: Vector3, radii: Vector3, segs: int, rings: int, low: Color, high: Color, rng: RandomNumberGenerator, jitter: float, record := true, turn := Basis.IDENTITY) -> void:
	if record:
		mass(center, radii, low, high)
	var base := verts.size()
	var dirs: Array[Vector3] = [Vector3.UP]
	var twist := rng.randf() * TAU
	for ring in rings:
		var lat := PI * (ring + 1) / (rings + 1)
		for s in segs:
			var lon := twist + TAU * (s + 0.5 * (ring % 2)) / segs
			dirs.append(Vector3(sin(lat) * cos(lon), cos(lat), sin(lat) * sin(lon)))
	dirs.append(Vector3.DOWN)
	var bottom := _crown_c.y - _crown_r.y
	for d in dirs:
		var k := 1.0 + (rng.randf() - 0.5) * 2.0 * jitter
		var p := center + turn * (d * radii * k)
		var own := (turn * (d / radii)).normalized()
		var crown := ((p - _crown_c) / (_crown_r * _crown_r)).normalized()
		verts.append(p)
		normals.append(own.lerp(crown, CROWN_BLEND).normalized())
		smooth.append(own)
		var h := clampf((p.y - bottom) / (2.0 * _crown_r.y), 0.0, 1.0)
		var t := clampf(0.3 + 0.3 * own.y + 0.25 * h + 0.2 * own.dot(crown), 0.0, 1.0)
		var c := low.lerp(high, t * t * (3.0 - 2.0 * t)) * rng.randf_range(0.88, 1.1)
		_color(c, 1.0)
	var top := base
	var bot := base + dirs.size() - 1
	for s in segs:
		var s1 := (s + 1) % segs
		_tri(top, base + 1 + s1, base + 1 + s, center)
		_tri(bot, base + 1 + (rings - 1) * segs + s, base + 1 + (rings - 1) * segs + s1, center)
	for ring in rings - 1:
		var r0 := base + 1 + ring * segs
		var r1 := r0 + segs
		for s in segs:
			var s1 := (s + 1) % segs
			_tri(r0 + s, r0 + s1, r1 + s, center)
			_tri(r0 + s1, r1 + s1, r1 + s, center)


## Records a foliage mass (made of smaller pieces) for the merged mid model.
func mass(center: Vector3, radii: Vector3, low: Color, high: Color) -> void:
	lumps.append({"c": center, "r": radii, "low": low, "high": high})


## Stretches the model so its top is at `height` and its wider horizontal extent is `crown`,
## about the trunk's foot (the origin). Normals follow the stretch.
func fit(height: float, crown: float) -> void:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for v in verts:
		lo = lo.min(v)
		hi = hi.max(v)
	var sxz := crown / maxf(hi.x - lo.x, hi.z - lo.z)
	var s := Vector3(sxz, height / hi.y, sxz)
	for i in verts.size():
		verts[i] *= s
		normals[i] = (normals[i] / s).normalized()
		smooth[i] = (smooth[i] / s).normalized()


func to_mesh() -> ArrayMesh:
	var custom := PackedFloat32Array()
	for i in smooth.size():  # w: the foliage flag, so the outline hull can leave foliage to the post pass
		custom.append_array([smooth[i].x, smooth[i].y, smooth[i].z, uv2s[i].y])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


## The cheap stand-in: the stems as straight `sides`-sided tubes and the lumps merged into `groups`
## lumps (nearby masses, tiers kept apart), each spanning its members' bounds, a shade darker.
func merged(groups: int, sides: int, segs: int, rings: int) -> TreeMeshBuilder:
	var out := TreeMeshBuilder.new()
	out.set_crown(_crown_c, _crown_r)
	for st in stems:
		out.tube(PackedVector3Array([st.a, st.b]), PackedFloat32Array([st.r0, st.r1]), sides, PackedColorArray([st.color * 0.9, st.color]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for members in _cluster(mini(groups, lumps.size())):
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var low := Color(0, 0, 0)
		var high := Color(0, 0, 0)
		var volume := 0.0
		for m: Dictionary in members:
			lo = lo.min(m.c - m.r)
			hi = hi.max(m.c + m.r)
			low += m.low / members.size()
			high += m.high / members.size()
			volume += m.r.x * m.r.y * m.r.z
		var half := (hi - lo) * 0.5
		half.y = maxf(half.y, MID_MIN_DEPTH * maxf(half.x, half.z))  # lumps, not discs
		# a loose group (gum clumps far apart) gets a narrower lump: about its members' volume
		var k := clampf(sqrt(volume / (half.x * half.y * half.z)), 0.55, 0.9)
		out.lump((lo + hi) * 0.5, Vector3(half.x * k, half.y, half.z * k), segs, rings, low * MID_SHADE, high * MID_SHADE, rng, 0.18)
	return out


## k-means on the lump centers, vertical distance weighted double so tiers stay apart.
func _cluster(k: int) -> Array:
	var order := lumps.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.c.y < b.c.y)
	var centers: Array[Vector3] = []
	for i in k:
		centers.append(order[int((i + 0.5) * order.size() / k)].c)
	var groups := []
	for it in 8:
		groups = []
		for i in k:
			groups.append([])
		for m in order:
			var best := 0
			for i in k:
				if _dist(m.c, centers[i]) < _dist(m.c, centers[best]):
					best = i
			groups[best].append(m)
		for i in k:
			if not groups[i].is_empty():
				var sum := Vector3.ZERO
				for m in groups[i]:
					sum += m.c
				centers[i] = sum / groups[i].size()
	return groups.filter(func(g: Array) -> bool: return not g.is_empty())


static func _dist(a: Vector3, b: Vector3) -> float:
	var d := a - b
	return d.x * d.x + 4.0 * d.y * d.y + d.z * d.z


func _color(c: Color, foliage: float) -> void:
	uvs.append(Vector2(c.r, c.g))
	uv2s.append(Vector2(c.b, foliage))


## One triangle, wound clockwise as seen from outside (away from `inside`).
func _tri(a: int, b: int, c: int, inside: Vector3) -> void:
	var face := (verts[b] - verts[a]).cross(verts[c] - verts[a])
	var out := (verts[a] + verts[b] + verts[c]) / 3.0 - inside
	if face.dot(out) > 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])
