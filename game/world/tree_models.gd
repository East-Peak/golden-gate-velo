class_name TreeModels
extends RefCounted
## Trees built in code, true size, from a trunk and displaced canopy masses with smooth normals.
## Kinds: Monterey cypress (broad, wind-flattened crown), Monterey pine (tall bare trunk, crown
## clumps up top), blue-gum eucalyptus (tall, narrow, hanging tufts), a round street/specimen
## tree and a shrub. Near models are for the first couple hundred meters; far models are single
## blobs. All meshes are closed and carry smooth normals in CUSTOM0 for the outline hull.

enum Kind { CYPRESS, PINE, EUCALYPTUS, STREET, SHRUB }

const BARK := Color(0.30, 0.22, 0.17)
const BARK_GUM := Color(0.62, 0.58, 0.52)
const CANOPY := {
	Kind.CYPRESS: [Color(0.10, 0.25, 0.14), Color(0.22, 0.40, 0.19)],
	Kind.PINE: [Color(0.13, 0.28, 0.15), Color(0.27, 0.42, 0.20)],
	Kind.EUCALYPTUS: [Color(0.22, 0.32, 0.22), Color(0.40, 0.50, 0.34)],
	Kind.STREET: [Color(0.17, 0.32, 0.14), Color(0.33, 0.47, 0.20)],
	Kind.SHRUB: [Color(0.20, 0.30, 0.14), Color(0.36, 0.44, 0.20)],
}

static var _cache := {}


static func mesh(kind: int, far: bool) -> ArrayMesh:
	var key := kind * 2 + (1 if far else 0)
	if not _cache.has(key):
		_cache[key] = _build(kind, far)
	return _cache[key]


static func _build(kind: int, far: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + kind
	var b := _Builder.new()
	var cols: Array = CANOPY[kind]
	var lo: Color = cols[0]
	var hi: Color = cols[1]
	var d := 0 if far else 1
	match kind:
		Kind.CYPRESS:
			if far:
				b.blob(Vector3(0, 11, 0), Vector3(8, 6, 8), lo, hi, rng, 0.25, 0)
			else:
				b.trunk(Vector3.ZERO, 9.0, 0.55, 0.25, BARK, 5)
				b.blob(Vector3(-2.5, 9.5, 1.0), Vector3(6.5, 3.4, 6.0), lo, hi, rng, 0.3, d)
				b.blob(Vector3(3.0, 10.5, -1.5), Vector3(6.0, 3.2, 5.5), lo, hi, rng, 0.3, d)
				b.blob(Vector3(0.0, 13.5, 0.0), Vector3(8.5, 3.0, 7.5), lo, hi, rng, 0.3, d)
				b.blob(Vector3(-1.0, 7.0, -3.0), Vector3(4.5, 2.4, 4.5), lo, hi, rng, 0.3, d)
		Kind.PINE:
			if far:
				b.blob(Vector3(0, 21, 0), Vector3(5.5, 5, 5.5), lo, hi, rng, 0.25, 0)
			else:
				b.trunk(Vector3.ZERO, 21.0, 0.5, 0.2, BARK, 5)
				b.blob(Vector3(1.0, 21.0, 0.5), Vector3(5.0, 3.4, 4.6), lo, hi, rng, 0.32, d)
				b.blob(Vector3(-3.0, 18.5, -1.0), Vector3(4.2, 2.6, 4.0), lo, hi, rng, 0.32, d)
				b.blob(Vector3(2.5, 16.0, 2.0), Vector3(3.6, 2.2, 3.4), lo, hi, rng, 0.32, d)
		Kind.EUCALYPTUS:
			if far:
				b.blob(Vector3(0, 19, 0), Vector3(3.8, 9, 3.8), lo, hi, rng, 0.25, 0)
			else:
				b.trunk(Vector3.ZERO, 22.0, 0.55, 0.22, BARK_GUM, 5)
				b.blob(Vector3(0.0, 21.0, 0.0), Vector3(3.2, 6.5, 3.0), lo, hi, rng, 0.35, d)
				b.blob(Vector3(2.4, 15.5, 1.0), Vector3(2.4, 4.0, 2.4), lo, hi, rng, 0.35, d)
				b.blob(Vector3(-2.2, 17.5, -1.2), Vector3(2.4, 4.2, 2.3), lo, hi, rng, 0.35, d)
				b.blob(Vector3(0.8, 26.0, -0.5), Vector3(2.2, 4.0, 2.2), lo, hi, rng, 0.35, d)
		Kind.STREET:
			if far:
				b.blob(Vector3(0, 6, 0), Vector3(3.5, 3.2, 3.5), lo, hi, rng, 0.25, 0)
			else:
				b.trunk(Vector3.ZERO, 3.2, 0.2, 0.13, BARK, 5)
				b.blob(Vector3(0, 6.0, 0), Vector3(3.6, 3.2, 3.6), lo, hi, rng, 0.3, d)
				b.blob(Vector3(1.6, 5.0, 1.0), Vector3(2.4, 2.0, 2.4), lo, hi, rng, 0.3, d)
		Kind.SHRUB:
			b.blob(Vector3(0, 1.1, 0), Vector3(1.8, 1.2, 1.8), lo, hi, rng, 0.3, d)
			if not far:
				b.blob(Vector3(1.2, 0.8, 0.6), Vector3(1.1, 0.8, 1.1), lo, hi, rng, 0.3, d)
	return b.to_mesh()


class _Builder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()

	func _color(c: Color) -> void:
		colors.append(c)
		uvs.append(Vector2(c.r, c.g))
		uv2s.append(Vector2(c.b, 0.0))

	## A displaced ellipsoid, colored dark at the bottom to light at the top.
	func blob(center: Vector3, radii: Vector3, low: Color, high: Color, rng: RandomNumberGenerator, bump: float, detail: int) -> void:
		var base := verts.size()
		var ico := _icosphere(detail)
		var vs: PackedVector3Array = ico[0]
		var offsets := PackedFloat32Array()
		for v in vs:
			offsets.append(1.0 + (rng.randf() - 0.5) * 2.0 * bump)
		var local_verts := PackedVector3Array()
		for i in vs.size():
			var v := vs[i]
			var p := center + Vector3(v.x * radii.x, v.y * radii.y, v.z * radii.z) * offsets[i]
			local_verts.append(p)
			verts.append(p)
			var t := clampf(v.y * 0.5 + 0.5, 0.0, 1.0)
			var shade := 0.88 + 0.24 * rng.randf()
			var c := low.lerp(high, t * t) * shade
			_color(Color(c.r, c.g, c.b))
			normals.append(Vector3.ZERO)
		var idx: PackedInt32Array = ico[1]
		for k in range(0, idx.size(), 3):
			var i0 := base + idx[k]
			var i1 := base + idx[k + 1]
			var i2 := base + idx[k + 2]
			var n := (verts[i1] - verts[i0]).cross(verts[i2] - verts[i0])
			normals[i0] += n
			normals[i1] += n
			normals[i2] += n
			# clockwise from outside is front: icosphere faces are listed counter-clockwise, so flip
			indices.append_array([i0, i2, i1])
		for i in vs.size():
			normals[base + i] = normals[base + i].normalized()

	## A tapered prism from `at` upward.
	func trunk(at: Vector3, height: float, r0: float, r1: float, color: Color, sides: int) -> void:
		var base := verts.size()
		for ring in 2:
			var r := r0 if ring == 0 else r1
			var y := 0.0 if ring == 0 else height
			for s in sides:
				var a := TAU * s / sides
				var dir := Vector3(cos(a), 0, sin(a))
				verts.append(at + Vector3(dir.x * r, y, dir.z * r))
				normals.append(dir)
				var shade := 1.0 if ring == 0 else 1.1
				_color(Color(color.r * shade, color.g * shade, color.b * shade))
		for s in sides:
			var s1 := (s + 1) % sides
			var a0 := base + s
			var a1 := base + s1
			var b0 := base + sides + s
			var b1 := base + sides + s1
			indices.append_array([a0, a1, b1, a0, b1, b0])
		# top cap hidden inside the canopy; bottom cap omitted (below ground)

	func to_mesh() -> ArrayMesh:
		var smooth := PackedFloat32Array()
		for n in normals:
			smooth.append_array([n.x, n.y, n.z, 0.0])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = indices
		arrays[Mesh.ARRAY_CUSTOM0] = smooth
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		return mesh

	static func _icosphere(level: int) -> Array:
		var t := (1.0 + sqrt(5.0)) / 2.0
		var vs := PackedVector3Array([
			Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
			Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
			Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
		for i in vs.size():
			vs[i] = vs[i].normalized()
		var faces := PackedInt32Array([
			0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
			3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
		for l in level:
			var cache := {}
			var out := PackedInt32Array()
			for k in range(0, faces.size(), 3):
				var m: Array[int] = []
				for e in 3:
					var a := faces[k + e]
					var b := faces[k + (e + 1) % 3]
					var key := mini(a, b) * 100000 + maxi(a, b)
					if not cache.has(key):
						cache[key] = vs.size()
						vs.append(((vs[a] + vs[b]) * 0.5).normalized())
					m.append(cache[key])
				out.append_array([faces[k], m[0], m[2], faces[k + 1], m[1], m[0], faces[k + 2], m[2], m[1], m[0], m[1], m[2]])
			faces = out
		return [vs, faces]
