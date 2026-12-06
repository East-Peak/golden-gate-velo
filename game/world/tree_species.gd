class_name TreeSpecies
extends RefCounted
## How each species grows, read from photographs of the real trees (Wikimedia Commons): a branch
## skeleton of bark tubes with foliage masses on it, each mass built from many small jagged pieces
## so the outline is ragged foliage, not one smooth blob. Sizes here are rough;
## TreeMeshBuilder.fit() then stretches each model to its exact nominal size.
##   Monterey cypress  young: a dense dark cone, foliage to the ground. Open-grown: a short
##     massive trunk splitting into sculpted limbs under a wide, flat, layered umbrella of
##     horizontal plates. Planted stand (the Presidio forest): tall bare twin stems with dead stubs
##     and a high crown of flat plates, flat-topped.
##   Monterey pine  young: a bushy cone of tufted whorls. Mature: a straight dark trunk bare for
##     half its height, limbs spreading then drooping, a rounded-to-flat crown of tufts with sky
##     between them.
##   Blue gum  a pale trunk (rough tan bark at the foot) forking into steep leaders, thin limbs
##     with gray-green foliage hanging in clumps at their ends, narrow and see-through.
##   Street tree  a generic small rounded tree; shrub  a low mound.

const BARK_CYPRESS := Color(0.47, 0.44, 0.40)
const BARK_PINE := Color(0.44, 0.33, 0.27)
const BARK_GUM := Color(0.86, 0.82, 0.74)
const BARK_GUM_FOOT := Color(0.58, 0.50, 0.42)
const BARK_STREET := Color(0.50, 0.45, 0.39)
const GOLDEN_ANGLE := 2.39996
const PIECE_SEGS := 6  # a piece is a jagged double pyramid: 12 triangles


## Builds the full-detail model of `kind` in size variant `variant`; size = (height, crown, base).
static func build(kind: int, variant: int, size: Vector3, foliage: Array) -> TreeMeshBuilder:
	var b := TreeMeshBuilder.new()
	var h := size.x
	var c := size.y
	var base := size.z
	b.set_crown(Vector3(0, h * (1.0 + base) * 0.5, 0), Vector3(c * 0.5, h * (1.0 - base) * 0.5, c * 0.5))
	var g := _Grower.new(b, foliage[0], foliage[1], 1000 + kind * 10 + variant)
	match [kind, variant]:
		[TreeModels.Kind.CYPRESS, 0]:
			_cypress_young(g, h, c)
		[TreeModels.Kind.CYPRESS, 1]:
			_cypress_open(g, h, c)
		[TreeModels.Kind.CYPRESS, 2]:
			_cypress_stand(g, h, c)
		[TreeModels.Kind.PINE, 0]:
			_pine_young(g, h, c)
		[TreeModels.Kind.PINE, 1]:
			_pine_mature(g, h, c)
		[TreeModels.Kind.EUCALYPTUS, 0]:
			_gum(g, h, c, false)
		[TreeModels.Kind.EUCALYPTUS, 1]:
			_gum(g, h, c, true)
		[TreeModels.Kind.STREET, 0]:
			_street(g, h, c)
		_:
			_shrub(g, h, c)
	return b


static func _cypress_young(g: _Grower, h: float, c: float) -> void:
	g.limb(g.path(Vector3.ZERO, Vector3.UP, h * 0.85, 2, Vector3.ZERO, 0.05), 0.22, 0.06, 5, BARK_CYPRESS, true)
	for i in 6:  # masses recorded for the mid model; the cone itself is filled piece by piece
		var f := (i + 0.5) / 6.0
		var r := c * 0.5 * (1.0 - f * 0.8)
		g.b.mass(Vector3(0, h * (0.08 + 0.88 * f), 0), Vector3(r, h * 0.09, r), g.lo, g.hi)
	for i in 92:
		var f := pow(g.rng.randf(), 0.8)
		var y := h * (0.07 + 0.88 * f)
		var r := c * 0.5 * pow(1.0 - f * 0.92, 0.85)
		var a := g.rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * r * g.rng.randf_range(0.4, 0.82) + Vector3(0, y, 0)
		var s := maxf(r * 0.4, c * 0.08)
		g.piece(p, Vector3(s, s * 0.75, s), 0.3)


static func _cypress_open(g: _Grower, h: float, c: float) -> void:
	var top := Vector3(0.3, h * 0.21, 0.1)
	g.limb(PackedVector3Array([Vector3.ZERO, Vector3(0.1, h * 0.1, 0.0), top]), 0.85, 0.62, 7, BARK_CYPRESS, true)
	for i in 4:
		var a := TAU * i / 4 + g.rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		# a sculpted limb arching out and up, carrying plates in tiers: the outer low one at its
		# end, two more on branches that climb back toward the crown's flat top
		var path := g.path(top, out * 0.85 + Vector3.UP * 0.8, h * 0.48, 4, Vector3(0, -0.1, 0), 0.12)
		g.limb(path, 0.48, 0.15, 6, BARK_CYPRESS, i < 2)
		g.plate(path[path.size() - 1] + Vector3(0, 0.3, 0), Vector3(c * 0.21, h * 0.07, c * 0.19), 7)
		for j in 2:
			var from := path[1 + j]
			var to := Vector3(from.x * (0.75 - 0.25 * j), h * (0.72 + 0.17 * j), from.z * (0.75 - 0.25 * j))
			var twig := g.path(from, to - from, from.distance_to(to), 2, Vector3.ZERO, 0.1)
			g.limb(twig, 0.22 - 0.06 * j, 0.07, 5, BARK_CYPRESS)
			g.plate(twig[twig.size() - 1] + Vector3(0, 0.2, 0), Vector3(c * (0.22 + 0.02 * j), h * 0.065, c * (0.2 + 0.02 * j)), 7)


static func _cypress_stand(g: _Grower, h: float, c: float) -> void:
	var main := g.path(Vector3.ZERO, Vector3(0.05, 1, 0.02), h * 0.9, 4, Vector3.ZERO, 0.03)
	var twin := g.path(Vector3(0.35, 0, 0.2), Vector3(0.12, 1, 0.08), h * 0.78, 4, Vector3.ZERO, 0.04)
	g.limb(main, 0.55, 0.14, 7, BARK_CYPRESS, true)
	g.limb(twin, 0.4, 0.12, 6, BARK_CYPRESS, true)
	for i in 3:  # dead stubs on the bare trunk
		var a := g.rng.randf() * TAU
		var dir := Vector3(cos(a), g.rng.randf_range(-0.3, 0.2), sin(a))
		g.limb(g.path(_along(main, 0.25 + 0.08 * i), dir, g.rng.randf_range(1.2, 2.2), 1, Vector3.ZERO, 0.0), 0.1, 0.03, 4, BARK_CYPRESS)
	for i in 6:
		var a := i * GOLDEN_ANGLE
		var at := _along(main if i % 2 == 0 else twin, 0.5 + 0.42 * i / 6.0)
		var out := Vector3(cos(a), 0, sin(a))
		var path := g.path(at, out * 0.85 + Vector3.UP * 0.45, g.rng.randf_range(c * 0.26, c * 0.38), 2, Vector3(0, 0.05, 0), 0.1)
		g.limb(path, 0.17, 0.06, 5, BARK_CYPRESS)
		g.plate(path[path.size() - 1] + Vector3(0, 0.4, 0), Vector3(c * 0.21, h * 0.05, c * 0.19), 7)
	for i in 5:  # plates hugging the stems in tiers
		var a := g.rng.randf() * TAU
		var r := c * (0.17 + 0.025 * i)
		var off := Vector3(cos(a), 0, sin(a)) * c * 0.08
		g.plate(Vector3(off.x + 0.3, h * (0.52 + 0.1 * i), off.z + 0.2), Vector3(r, h * 0.05, r * 0.9), 7)
	# the flat top: two broad plates
	g.plate(Vector3(-c * 0.12, h * 0.95, 0.2), Vector3(c * 0.27, h * 0.05, c * 0.23), 10)
	g.plate(Vector3(c * 0.15, h * 0.925, -0.4), Vector3(c * 0.23, h * 0.05, c * 0.21), 9)


static func _pine_young(g: _Grower, h: float, c: float) -> void:
	g.limb(g.path(Vector3.ZERO, Vector3.UP, h * 0.92, 2, Vector3.ZERO, 0.04), 0.2, 0.05, 5, BARK_PINE, true)
	for i in 5:
		var f := (i + 0.5) / 5.0
		var y := h * (0.12 + 0.72 * f)
		var reach := c * 0.5 * (1.0 - f * 0.75)
		var t := 0.6 + 0.5 * (1.0 - f)
		for j in 4:
			var a := TAU * j / 4 + i * 0.8 + g.rng.randf_range(-0.3, 0.3)
			var out := Vector3(cos(a), 0, sin(a))
			var end := Vector3(0, y, 0) + out * (reach - t * 0.7) + Vector3.UP * reach * 0.25
			g.limb(PackedVector3Array([Vector3(0, y, 0), end]), 0.06, 0.025, 3, BARK_PINE)
			g.tuft(end, Vector3(t, t * 0.75, t), 3)
	g.tuft(Vector3(0, h * 0.88, 0), Vector3(0.6, h * 0.1, 0.6), 3)


static func _pine_mature(g: _Grower, h: float, c: float) -> void:
	var trunk := g.path(Vector3.ZERO, Vector3(0.04, 1, 0.02), h * 0.9, 4, Vector3(0.02, 0, 0), 0.04)
	g.limb(trunk, 0.5, 0.14, 7, BARK_PINE, true)
	var limbs := 9
	for i in limbs:
		var f := float(i) / (limbs - 1)
		var a := i * GOLDEN_ANGLE
		var out := Vector3(cos(a), 0, sin(a))
		var reach := c * lerpf(0.42, 0.2, f)
		var path := g.path(_along(trunk, 0.54 + 0.38 * f), out + Vector3.UP * lerpf(0.3, 1.0, f), reach, 3, Vector3(0, lerpf(-0.25, 0.0, f), 0), 0.15)
		g.limb(path, lerpf(0.17, 0.1, f), 0.04, 5, BARK_PINE)
		var t := c * lerpf(0.15, 0.12, f)
		g.tuft(path[path.size() - 1] + Vector3(0, 0.3, 0), Vector3(t, t * 0.68, t * 0.95), 6)
		if f < 0.7:
			g.tuft(path[1] + Vector3(0, 0.6, 0), Vector3(t * 0.7, t * 0.55, t * 0.7), 4)
	var top := trunk[trunk.size() - 1]
	g.tuft(top + Vector3(0.6, h * 0.03, 0.3), Vector3(c * 0.16, h * 0.05, c * 0.15), 6)
	g.tuft(top + Vector3(-1.0, 0.0, -0.8), Vector3(c * 0.14, h * 0.045, c * 0.13), 5)


static func _gum(g: _Grower, h: float, c: float, mature: bool) -> void:
	var trunk := g.path(Vector3.ZERO, Vector3(0.05, 1, -0.03), h * (0.55 if mature else 0.95), 4, Vector3(0.0, 0, 0.02), 0.05)
	var colors := PackedColorArray([BARK_GUM_FOOT, BARK_GUM.lerp(BARK_GUM_FOOT, 0.3), BARK_GUM, BARK_GUM, BARK_GUM])
	var r0 := 0.6 if mature else 0.2
	g.b.tube(trunk, _taper(r0, r0 * (0.5 if mature else 0.2), trunk.size()), 7 if mature else 5, colors, true)
	var tops: Array[PackedVector3Array] = [trunk]
	if mature:
		for i in 3:  # steep leaders from the fork
			var a := TAU * i / 3 + 0.4
			var out := Vector3(cos(a), 0, sin(a))
			var leader := g.path(trunk[trunk.size() - 1], out * (0.28 if i < 2 else 0.4) + Vector3.UP, h * (0.42 if i < 2 else 0.3), 3, Vector3.ZERO, 0.08)
			g.limb(leader, 0.28, 0.07, 6, BARK_GUM, i < 2)
			tops.append(leader)
	var limbs := 13 if mature else 7
	var s := c * (0.125 if mature else 0.15)
	for i in limbs:
		var f := float(i) / (limbs - 1)
		var out := Vector3(cos(i * GOLDEN_ANGLE), 0, sin(i * GOLDEN_ANGLE))
		# mature limbs leave the leaders above the fork; a young tree's leave its one stem
		var at := _along(tops[i % 4], lerpf(0.8, 1.0, f) if i % 4 == 0 else lerpf(0.0, 0.75, f)) if mature else _along(trunk, lerpf(0.3, 0.85, f))
		var path := g.path(at, out * 0.62 + Vector3.UP, c * lerpf(0.42, 0.3, f), 3, Vector3(0, -0.22, 0), 0.12)
		g.limb(path, 0.1 if mature else 0.06, 0.03, 3, BARK_GUM)
		g.hang(path[path.size() - 1] - Vector3(0, s * 0.6, 0), Vector3(s, s * 1.4, s * 0.9), 4)
		if mature and i % 3 == 0:
			g.hang(path[1] - Vector3(0, s * 0.4, 0), Vector3(s * 0.75, s * 1.1, s * 0.7), 3)
	for top in tops.slice(1 if mature else 0):
		g.hang(top[top.size() - 1] - Vector3(0, s * 0.5, 0), Vector3(s * 1.2, s * 1.6, s * 1.1), 5)


static func _street(g: _Grower, h: float, c: float) -> void:
	var fork := Vector3(0, h * 0.32, 0)
	g.limb(PackedVector3Array([Vector3.ZERO, fork]), 0.25, 0.19, 6, BARK_STREET, true)
	for i in 4:
		var a := TAU * i / 4 + 0.3
		var out := Vector3(cos(a), 0, sin(a))
		var path := g.path(fork, out * 0.7 + Vector3.UP, h * 0.38, 2, Vector3.ZERO, 0.1)
		g.limb(path, 0.16, 0.06, 5, BARK_STREET)
		var r := c * 0.24
		g.tuft(path[path.size() - 1] + out * 0.4, Vector3(r, r * 0.8, r), 11)
	g.tuft(Vector3(0, h * 0.8, 0), Vector3(c * 0.3, h * 0.2, c * 0.28), 14)
	for i in 3:
		var a := TAU * i / 3 + 1.0
		g.tuft(Vector3(cos(a) * c * 0.22, h * 0.5, sin(a) * c * 0.22), Vector3(c * 0.2, h * 0.14, c * 0.2), 8)


static func _shrub(g: _Grower, h: float, c: float) -> void:
	g.tuft(Vector3(0, h * 0.5, 0), Vector3(c * 0.36, h * 0.45, c * 0.34), 8)
	for i in 3:
		var a := TAU * i / 3 + 0.5
		g.tuft(Vector3(cos(a) * c * 0.24, h * 0.32, sin(a) * c * 0.24), Vector3(c * 0.26, h * 0.3, c * 0.24), 5)


## The point a share `f` of the way along a path's points (by index, which is near enough).
static func _along(path: PackedVector3Array, f: float) -> Vector3:
	var x := clampf(f, 0.0, 1.0) * (path.size() - 1)
	var i := mini(floori(x), path.size() - 2)
	return path[i].lerp(path[i + 1], x - i)


static func _taper(r0: float, r1: float, n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in n:
		out.append(lerpf(r0, r1, float(i) / (n - 1)))
	return out


## One tree's growth helpers: its builder, foliage colors and random stream.
class _Grower:
	var b: TreeMeshBuilder
	var lo: Color
	var hi: Color
	var rng := RandomNumberGenerator.new()

	func _init(builder: TreeMeshBuilder, low: Color, high: Color, seed_value: int) -> void:
		b = builder
		lo = low
		hi = high
		rng.seed = seed_value

	## A branch path from `start` heading `dir`, `steps` segments of a total `length`, bending
	## toward `pull` a little each step and wandering by up to `wander`.
	func path(start: Vector3, dir: Vector3, length: float, steps: int, pull: Vector3, wander: float) -> PackedVector3Array:
		var out := PackedVector3Array([start])
		var d := dir.normalized()
		var p := start
		for i in steps:
			var w := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * wander
			d = (d + pull + w).normalized()
			p += d * length / steps
			out.append(p)
		return out

	func limb(p: PackedVector3Array, r0: float, r1: float, sides: int, color: Color, stem := false) -> void:
		var colors := PackedColorArray()
		for i in p.size():
			colors.append(color * lerpf(0.9, 1.06, float(i) / (p.size() - 1)))
		b.tube(p, TreeSpecies._taper(r0, r1, p.size()), sides, colors, stem)

	## One small jagged foliage piece.
	func piece(center: Vector3, radii: Vector3, jitter: float) -> void:
		var tone := rng.randf_range(0.86, 1.1)  # each piece its own shade, so the crown reads as foliage
		b.lump(center, radii, TreeSpecies.PIECE_SEGS, 1, lo * tone, hi * tone, rng, jitter, false)

	## A foliage mass of `n` pieces inside the ellipsoid, crowded toward its surface; `flat`
	## squashes the pieces, `hang` drops each piece's lower half.
	func cluster(center: Vector3, radii: Vector3, n: int, size: float, flat: float, hang: float) -> void:
		b.mass(center, radii, lo, hi)
		for k in n:
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			var p := center + d * radii * pow(rng.randf(), 0.4) * 0.72
			var s := size * (radii.x + radii.z) * 0.5 * rng.randf_range(0.8, 1.2)
			piece(p - Vector3(0, s * hang, 0), Vector3(s, s * flat * (1.0 + hang), s), 0.3)

	## A cypress plate: wide, thin, layered.
	func plate(center: Vector3, radii: Vector3, n: int) -> void:
		cluster(center, radii, n, 0.42, 0.45, 0.0)

	## A pine or broadleaf tuft: rounded.
	func tuft(center: Vector3, radii: Vector3, n: int) -> void:
		cluster(center, radii, n, 0.4, 0.95, 0.0)

	## A blue-gum clump: loose pieces hanging down.
	func hang(center: Vector3, radii: Vector3, n: int) -> void:
		cluster(center, radii, n, 0.45, 0.9, 0.6)
