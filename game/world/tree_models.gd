class_name TreeModels
extends RefCounted
## Trees built in code at true size: a trunk (or a few limbs) and canopy masses, each mass a
## gently displaced ellipsoid with smooth ellipsoid normals so the toon bands do the stylizing.
## Kinds: Monterey cypress (broad, layered, flat-topped, deep green), Monterey pine (tall bare
## trunk, clumped crown), blue-gum eucalyptus (pale trunk, tall narrow gray-green crown), a round
## street tree and a shrub. Three levels of detail (TreeLodPlan says where each is drawn):
##   NEAR  the full model, outlined, for the first ~150 m
##   MID   two masses and a trunk, a few dozen triangles
##   FAR   one generic crown shared by every kind, shaped and colored per instance (far_shape)
## Instanced meshes carry their color in UV (r, g) and UV2.x (b) and no vertex COLOR: the engine
## multiplies the instance color with it, which squared the tint and turned shaded foliage black.
## The instance color is a tint.
## All meshes are closed and carry smooth normals in CUSTOM0 for the outline hull.

enum Kind { CYPRESS, PINE, EUCALYPTUS, STREET, SHRUB }

const BARK := Color(0.29, 0.22, 0.17)
const BARK_GUM := Color(0.80, 0.76, 0.68)
## [shadow side, sunlit top] per kind, sRGB.
const CANOPY := {
	Kind.CYPRESS: [Color(0.16, 0.29, 0.15), Color(0.33, 0.50, 0.22)],
	Kind.PINE: [Color(0.18, 0.32, 0.16), Color(0.37, 0.53, 0.24)],
	Kind.EUCALYPTUS: [Color(0.34, 0.41, 0.32), Color(0.60, 0.66, 0.52)],
	Kind.STREET: [Color(0.22, 0.38, 0.16), Color(0.46, 0.60, 0.26)],
	Kind.SHRUB: [Color(0.22, 0.33, 0.16), Color(0.42, 0.52, 0.24)],
}
## Far crown per kind: [crown width m, tree height m, crown base as a share of the height].
const FAR_SHAPE := {
	Kind.CYPRESS: [15.0, 23.0, 0.32],
	Kind.PINE: [11.0, 25.0, 0.50],
	Kind.EUCALYPTUS: [9.0, 30.0, 0.42],
	Kind.STREET: [8.0, 11.0, 0.32],
	Kind.SHRUB: [2.6, 2.0, 0.0],
}
const FAR_CROWN_BASE := 0.4  # the generic far mesh's crown spans this share of the height to the top

static var _cache := {}


static func mesh(kind: int, lod: int) -> ArrayMesh:
	var key := kind * 3 + lod
	if not _cache.has(key):
		_cache[key] = _build(kind, lod)
	return _cache[key]


## The single far mesh: a unit crown (width 1, height 1, base at FAR_CROWN_BASE), neutral gray
## shading from bottom to top; far instances are scaled and tinted to their kind.
static func far_mesh() -> ArrayMesh:
	if not _cache.has("far"):
		var b := _Builder.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var mid := (1.0 + FAR_CROWN_BASE) * 0.5
		var half := (1.0 - FAR_CROWN_BASE) * 0.5
		b.blob(Vector3(0, mid, 0), Vector3(0.5, half, 0.5), Color(0.72, 0.72, 0.72), Color(1.0, 1.0, 1.0), rng, 0.0, 0)
		_cache["far"] = b.to_mesh()
	return _cache["far"]


## Per-instance scale (x/z, y) that turns far_mesh() into this kind's crown at size factor `s`.
static func far_scale(kind: int, s: float) -> Vector2:
	var shape: Array = FAR_SHAPE[kind]
	var height: float = shape[1] * s
	# stretch the generic crown down to this kind's own crown base
	var crown: float = height * (1.0 - shape[2])
	return Vector2(shape[0] * s, crown / (1.0 - FAR_CROWN_BASE))


## Far instance color: the kind's mid canopy tone.
static func far_color(kind: int) -> Color:
	var cols: Array = CANOPY[kind]
	return (cols[0] as Color).lerp(cols[1], 0.55)


static func _build(kind: int, lod: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + kind
	var b := _Builder.new()
	var cols: Array = CANOPY[kind]
	var lo: Color = cols[0]
	var hi: Color = cols[1]
	var near := lod == TreeLodPlan.Lod.NEAR
	var d := 1 if near else 0
	var bump := 0.10 if near else 0.0
	match kind:
		Kind.CYPRESS:
			# wind-shaped: limbs fan out from a short trunk, crown in flat layered tiers
			b.trunk(Vector3.ZERO, Vector3(0, 9.0, 0), 0.65, 0.4, BARK, 6 if near else 4)
			if near:
				b.trunk(Vector3(0, 5.0, 0), Vector3(-3.6, 11.5, 1.4), 0.38, 0.22, BARK, 5)
				b.trunk(Vector3(0, 6.0, 0), Vector3(3.8, 12.5, -1.6), 0.36, 0.2, BARK, 5)
				b.blob(Vector3(-3.6, 12.0, 1.4), Vector3(5.4, 2.6, 5.0), lo, hi, rng, bump, d)
				b.blob(Vector3(3.8, 13.2, -1.6), Vector3(5.2, 2.5, 4.8), lo, hi, rng, bump, d)
				b.blob(Vector3(0.6, 16.5, 0.4), Vector3(7.2, 3.0, 6.6), lo, hi, rng, bump, d)
				b.blob(Vector3(-1.2, 20.0, -0.8), Vector3(5.6, 2.4, 5.2), lo, hi, rng, bump, d)
				b.blob(Vector3(2.0, 10.8, 3.4), Vector3(3.6, 1.9, 3.4), lo, hi, rng, bump, d)
			else:
				b.blob(Vector3(0, 13.0, 0), Vector3(7.4, 3.6, 6.8), lo, hi, rng, bump, d)
				b.blob(Vector3(-0.6, 18.6, -0.4), Vector3(6.2, 3.4, 5.8), lo, hi, rng, bump, d)
		Kind.PINE:
			b.trunk(Vector3.ZERO, Vector3(0.4, 19.0, 0.2), 0.5, 0.25, BARK, 6 if near else 4)
			if near:
				b.blob(Vector3(0.8, 21.5, 0.4), Vector3(4.6, 2.8, 4.3), lo, hi, rng, bump, d)
				b.blob(Vector3(-2.6, 18.6, -1.0), Vector3(3.8, 2.3, 3.6), lo, hi, rng, bump, d)
				b.blob(Vector3(2.8, 16.2, 1.8), Vector3(3.4, 2.0, 3.2), lo, hi, rng, bump, d)
				b.blob(Vector3(-0.8, 14.4, 2.4), Vector3(2.8, 1.7, 2.6), lo, hi, rng, bump, d)
			else:
				b.blob(Vector3(0.4, 20.6, 0.2), Vector3(5.0, 3.2, 4.6), lo, hi, rng, bump, d)
				b.blob(Vector3(0.6, 16.0, 1.2), Vector3(3.6, 2.4, 3.4), lo, hi, rng, bump, d)
		Kind.EUCALYPTUS:
			b.trunk(Vector3.ZERO, Vector3(0.3, 27.0, -0.2), 0.55, 0.2, BARK_GUM, 6 if near else 4)
			if near:
				b.trunk(Vector3(0.1, 11.0, 0), Vector3(2.6, 17.0, 1.0), 0.22, 0.12, BARK_GUM, 4)
				b.blob(Vector3(0.3, 25.0, -0.2), Vector3(3.6, 5.2, 3.4), lo, hi, rng, bump, d)
				b.blob(Vector3(2.6, 18.0, 1.0), Vector3(2.8, 3.8, 2.6), lo, hi, rng, bump, d)
				b.blob(Vector3(-2.0, 20.0, -1.2), Vector3(2.8, 4.0, 2.6), lo, hi, rng, bump, d)
				b.blob(Vector3(-0.4, 15.0, 1.6), Vector3(2.0, 2.6, 2.0), lo, hi, rng, bump, d)
			else:
				b.blob(Vector3(0.2, 23.5, -0.1), Vector3(4.0, 6.2, 3.8), lo, hi, rng, bump, d)
				b.blob(Vector3(0.6, 16.8, 0.4), Vector3(3.0, 3.6, 2.8), lo, hi, rng, bump, d)
		Kind.STREET:
			b.trunk(Vector3.ZERO, Vector3(0, 5.0, 0), 0.24, 0.16, BARK, 6 if near else 4)
			b.blob(Vector3(0, 7.6, 0), Vector3(3.8, 3.3, 3.8), lo, hi, rng, bump, d)
			if near:
				b.blob(Vector3(1.8, 6.4, 1.0), Vector3(2.5, 2.1, 2.5), lo, hi, rng, bump, d)
				b.blob(Vector3(-1.4, 9.4, -0.8), Vector3(2.4, 1.9, 2.4), lo, hi, rng, bump, d)
		Kind.SHRUB:
			b.blob(Vector3(0, 0.9, 0), Vector3(1.4, 1.0, 1.4), lo, hi, rng, bump, d)
			if near:
				b.blob(Vector3(1.0, 0.7, 0.5), Vector3(0.9, 0.7, 0.9), lo, hi, rng, bump, d)
	return b.to_mesh()


class _Builder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()

	func _color(c: Color) -> void:
		uvs.append(Vector2(c.r, c.g))
		uv2s.append(Vector2(c.b, 0.0))

	## A gently displaced ellipsoid, darker underneath and in the core, lighter on top. Normals are
	## the ellipsoid's own, so shading stays smooth whatever the facet count.
	func blob(center: Vector3, radii: Vector3, low: Color, high: Color, rng: RandomNumberGenerator, bump: float, detail: int) -> void:
		var base := verts.size()
		var ico := _icosphere(detail)
		var vs: PackedVector3Array = ico[0]
		for v in vs:
			var k := 1.0 + (rng.randf() - 0.5) * 2.0 * bump
			verts.append(center + Vector3(v.x * radii.x, v.y * radii.y, v.z * radii.z) * k)
			normals.append(Vector3(v.x / radii.x, v.y / radii.y, v.z / radii.z).normalized())
			var t := clampf(v.y * 0.5 + 0.5, 0.0, 1.0)
			var c := low.lerp(high, t * t * (3.0 - 2.0 * t)) * (0.94 + 0.12 * rng.randf())
			_color(Color(c.r, c.g, c.b))
		var idx: PackedInt32Array = ico[1]
		for k in range(0, idx.size(), 3):
			# clockwise from outside is front: icosphere faces are listed counter-clockwise, so flip
			indices.append_array([base + idx[k], base + idx[k + 2], base + idx[k + 1]])

	## A tapered prism from `a` to `b`, open at both ends (hidden in the ground and the canopy).
	func trunk(a: Vector3, b: Vector3, r0: float, r1: float, color: Color, sides: int) -> void:
		var base := verts.size()
		var axis := (b - a).normalized()
		var u := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
		var w := u.cross(axis)  # same turning sense as the faces below expect (clockwise front)
		for ring in 2:
			var r := r0 if ring == 0 else r1
			var at := a if ring == 0 else b
			for s in sides:
				var ang := TAU * s / sides
				var dir := u * cos(ang) + w * sin(ang)
				verts.append(at + dir * r)
				normals.append(dir)
				var shade := 0.85 if ring == 0 else 1.0
				_color(Color(color.r * shade, color.g * shade, color.b * shade))
		for s in sides:
			var s1 := (s + 1) % sides
			var a0 := base + s
			var a1 := base + s1
			var b0 := base + sides + s
			var b1 := base + sides + s1
			indices.append_array([a0, a1, b1, a0, b1, b0])

	func to_mesh() -> ArrayMesh:
		var smooth := PackedFloat32Array()
		for n in normals:
			smooth.append_array([n.x, n.y, n.z, 0.0])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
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
