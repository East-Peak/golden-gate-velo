class_name TreeSpecies
extends RefCounted
## How each species grows, read from photographs of the real trees (Wikimedia Commons): a branch
## skeleton of bark tubes with foliage masses on it. A mass is one closed, faceted, displaced
## volume (flat plates for cypress, round tufts for pine, hanging clumps for gum) whose edge a few
## small pieces break up; leaf-scale detail is left to the shading. Sizes here are rough;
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
const BIG_MASS_M := 1.3  # masses at least this wide get the finer lump (48 triangles, else 24)
const STEM_WANDER := 0.012  # tall stems stay nearly straight
const FOOT_FLARE := 1.3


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
	g.limb(g.path(Vector3.ZERO, Vector3.UP, h * 0.85, 2, Vector3.ZERO, 0.01), 0.22, 0.06, 5, BARK_CYPRESS, true)
	# a dense cone: masses overlapping deeply, each off the axis a different way
	for i in 6:
		var f := (i + 0.5) / 6.0
		var r := c * 0.5 * pow(1.0 - f * 0.8, 0.9) * g.rng.randf_range(0.88, 1.06)
		var a := i * GOLDEN_ANGLE
		var off := Vector3(cos(a), 0, sin(a)) * r * 0.25
		g.tuft(Vector3(off.x, h * (0.1 + 0.8 * f), off.z), Vector3(r, h * 0.15, r * 0.88), 3 if i < 4 else 2)
	g.tuft(Vector3(0, h * 0.94, 0), Vector3(c * 0.12, h * 0.07, c * 0.11), 1)


static func _cypress_open(g: _Grower, h: float, c: float) -> void:
	var top := Vector3(0.3, h * 0.21, 0.1)
	g.trunk(PackedVector3Array([Vector3.ZERO, Vector3(0.1, h * 0.1, 0.0), top]), 0.85, 0.62, 7, BARK_CYPRESS)
	for i in 4:
		var a := TAU * i / 4 + g.rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		# a sculpted limb arching out and up, carrying plates in tiers: the outer low one at its
		# end, two more on branches that climb back toward the crown's flat top
		var path := g.path(top, out * 0.85 + Vector3.UP * 0.8, h * 0.48, 4, Vector3(0, -0.1, 0), 0.12)
		g.limb(path, 0.48, 0.15, 6, BARK_CYPRESS, i < 2)
		g.plate(path[path.size() - 1] + Vector3(0, 0.3, 0), Vector3(c * 0.21, h * 0.07, c * 0.19), 2)
		for j in 2:
			var from := path[1 + j]
			var to := Vector3(from.x * (0.75 - 0.25 * j), h * (0.72 + 0.17 * j), from.z * (0.75 - 0.25 * j))
			var twig := g.path(from, to - from, from.distance_to(to), 2, Vector3.ZERO, 0.1)
			g.limb(twig, 0.22 - 0.06 * j, 0.07, 5, BARK_CYPRESS)
			g.plate(twig[twig.size() - 1] + Vector3(0, 0.2, 0), Vector3(c * (0.22 + 0.02 * j), h * 0.065, c * (0.2 + 0.02 * j)), 2)


static func _cypress_stand(g: _Grower, h: float, c: float) -> void:
	var main := g.path(Vector3.ZERO, Vector3(0.03, 1, 0.01), h * 0.9, 4, Vector3.ZERO, STEM_WANDER)
	var twin := g.path(Vector3(0.35, 0, 0.2), Vector3(0.06, 1, 0.04), h * 0.78, 4, Vector3.ZERO, STEM_WANDER)
	g.trunk(main, 0.55, 0.14, 7, BARK_CYPRESS)
	g.trunk(twin, 0.4, 0.12, 6, BARK_CYPRESS)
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
		g.plate(path[path.size() - 1] + Vector3(0, 0.4, 0), Vector3(c * 0.21, h * 0.05, c * 0.19), 3)
	for i in 5:  # plates hugging the stems in tiers
		var a := g.rng.randf() * TAU
		var r := c * (0.17 + 0.025 * i)
		var off := Vector3(cos(a), 0, sin(a)) * c * 0.08
		g.plate(Vector3(off.x + 0.3, h * (0.52 + 0.1 * i), off.z + 0.2), Vector3(r, h * 0.05, r * 0.9), 2)
	# the flat top: two broad plates
	g.plate(Vector3(-c * 0.12, h * 0.95, 0.2), Vector3(c * 0.27, h * 0.05, c * 0.23), 4)
	g.plate(Vector3(c * 0.15, h * 0.925, -0.4), Vector3(c * 0.23, h * 0.05, c * 0.21), 3)


static func _pine_young(g: _Grower, h: float, c: float) -> void:
	g.limb(g.path(Vector3.ZERO, Vector3.UP, h * 0.92, 2, Vector3.ZERO, STEM_WANDER), 0.2, 0.05, 5, BARK_PINE, true)
	for i in 5:
		var f := (i + 0.5) / 5.0
		var y := h * (0.12 + 0.72 * f)
		var reach := c * 0.5 * (1.0 - f * 0.75)
		var t := 0.6 + 0.5 * (1.0 - f)
		for j in 3:
			var a := TAU * j / 3 + i * 1.1 + g.rng.randf_range(-0.4, 0.4)
			var out := Vector3(cos(a), 0, sin(a))
			var end := Vector3(0, y, 0) + out * (reach - t * 0.7) + Vector3.UP * (reach * 0.25 + g.rng.randf_range(-0.3, 0.3))
			g.limb(PackedVector3Array([Vector3(0, y, 0), end]), 0.06, 0.025, 3, BARK_PINE)
			g.tuft(end, Vector3(t, t * 0.75, t), 1)
	g.tuft(Vector3(0, h * 0.88, 0), Vector3(0.6, h * 0.1, 0.6), 1)


static func _pine_mature(g: _Grower, h: float, c: float) -> void:
	var trunk := g.path(Vector3.ZERO, Vector3(0.03, 1, 0.01), h * 0.9, 4, Vector3.ZERO, STEM_WANDER)
	g.trunk(trunk, 0.5, 0.14, 7, BARK_PINE)
	var limbs := 9
	for i in limbs:
		var f := float(i) / (limbs - 1)
		var a := i * GOLDEN_ANGLE
		var out := Vector3(cos(a), 0, sin(a))
		var reach := c * lerpf(0.42, 0.2, f)
		var path := g.path(_along(trunk, 0.54 + 0.38 * f), out + Vector3.UP * lerpf(0.3, 1.0, f), reach, 3, Vector3(0, lerpf(-0.25, 0.0, f), 0), 0.15)
		g.limb(path, lerpf(0.17, 0.1, f), 0.04, 5, BARK_PINE)
		var t := c * lerpf(0.15, 0.12, f)
		g.tuft(path[path.size() - 1] + Vector3(0, 0.3, 0), Vector3(t, t * 0.75, t * 0.95), 2)
		if f < 0.7:
			g.tuft(path[1] + Vector3(0, 0.6, 0), Vector3(t * 0.7, t * 0.6, t * 0.7), 1)
	# a rounded top of separate tufts
	var top := trunk[trunk.size() - 1]
	g.tuft(top + Vector3(0.6, h * 0.035, 0.3), Vector3(c * 0.15, h * 0.06, c * 0.14), 2)
	g.tuft(top + Vector3(-1.4, -h * 0.01, -1.0), Vector3(c * 0.12, h * 0.05, c * 0.11), 2)


static func _gum(g: _Grower, h: float, c: float, mature: bool) -> void:
	var trunk := g.path(Vector3.ZERO, Vector3(0.03, 1, -0.02), h * (0.55 if mature else 0.95), 4, Vector3.ZERO, STEM_WANDER)
	var colors := PackedColorArray([BARK_GUM_FOOT, BARK_GUM.lerp(BARK_GUM_FOOT, 0.35), BARK_GUM, BARK_GUM.lerp(BARK_GUM_FOOT, 0.12), BARK_GUM])
	var r0 := 0.6 if mature else 0.2
	g.b.tube(trunk, _flared(r0, r0 * (0.45 if mature else 0.2), trunk.size()), 7 if mature else 5, colors, true)
	var tops: Array[PackedVector3Array] = [trunk]
	if mature:
		for i in 3:  # steep leaders from the fork
			var a := TAU * i / 3 + 0.4
			var out := Vector3(cos(a), 0, sin(a))
			var leader := g.path(trunk[trunk.size() - 1], out * (0.28 if i < 2 else 0.4) + Vector3.UP, h * (0.42 if i < 2 else 0.3), 3, Vector3.ZERO, 0.04)
			g.limb(leader, 0.28, 0.07, 6, BARK_GUM)  # hidden in the mid model's merged crown
			tops.append(leader)
	var limbs := 11 if mature else 7
	var s := c * (0.125 if mature else 0.15)
	for i in limbs:
		var f := float(i) / (limbs - 1)
		var out := Vector3(cos(i * GOLDEN_ANGLE), 0, sin(i * GOLDEN_ANGLE))
		# mature limbs leave the leaders above the fork; a young tree's leave its one stem
		var at := _along(tops[i % 4], lerpf(0.8, 1.0, f) if i % 4 == 0 else lerpf(0.0, 0.75, f)) if mature else _along(trunk, lerpf(0.3, 0.85, f))
		var path := g.path(at, out * 0.62 + Vector3.UP, c * lerpf(0.42, 0.3, f), 3, Vector3(0, -0.22, 0), 0.12)
		g.limb(path, 0.1 if mature else 0.06, 0.03, 3, BARK_GUM)
		g.hang(path[path.size() - 1] - Vector3(0, s * 0.9, 0), Vector3(s * 0.8, s * 1.8, s * 0.7), 1 if mature else 2)
		if mature and i % 3 == 0:
			g.hang(path[1] - Vector3(0, s * 0.6, 0), Vector3(s * 0.6, s * 1.4, s * 0.55), 1)
	for top in tops.slice(1 if mature else 0):
		g.hang(top[top.size() - 1] - Vector3(0, s * 0.7, 0), Vector3(s, s * 2.0, s * 0.9), 2)


static func _street(g: _Grower, h: float, c: float) -> void:
	var fork := Vector3(0, h * 0.32, 0)
	g.limb(PackedVector3Array([Vector3.ZERO, fork]), 0.25, 0.19, 6, BARK_STREET, true)
	for i in 4:
		var a := TAU * i / 4 + 0.3
		var out := Vector3(cos(a), 0, sin(a))
		var path := g.path(fork, out * 0.7 + Vector3.UP, h * 0.38, 2, Vector3.ZERO, 0.1)
		g.limb(path, 0.16, 0.06, 5, BARK_STREET)
		var r := c * 0.24
		g.tuft(path[path.size() - 1] + out * 0.2, Vector3(r, r * 0.85, r), 3)
	g.tuft(Vector3(0, h * 0.8, 0), Vector3(c * 0.32, h * 0.21, c * 0.3), 4)
	for i in 3:
		var a := TAU * i / 3 + 1.0
		g.tuft(Vector3(cos(a) * c * 0.22, h * 0.5, sin(a) * c * 0.22), Vector3(c * 0.22, h * 0.16, c * 0.22), 2)


static func _shrub(g: _Grower, h: float, c: float) -> void:
	g.tuft(Vector3(0, h * 0.5, 0), Vector3(c * 0.36, h * 0.45, c * 0.34), 3)
	for i in 3:
		var a := TAU * i / 3 + 0.5
		g.tuft(Vector3(cos(a) * c * 0.24, h * 0.32, sin(a) * c * 0.24), Vector3(c * 0.26, h * 0.3, c * 0.24), 2)


## The point a share `f` of the way along a path's points (by index, which is near enough).
static func _along(path: PackedVector3Array, f: float) -> Vector3:
	var x := clampf(f, 0.0, 1.0) * (path.size() - 1)
	var i := mini(floori(x), path.size() - 2)
	return path[i].lerp(path[i + 1], x - i)


## A trunk's radii: flared at the foot, then tapering.
static func _flared(r0: float, r1: float, n: int) -> PackedFloat32Array:
	var out := _taper(r0, r1, n)
	out[0] = r0 * FOOT_FLARE
	return out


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

	## A trunk: flared at the foot, kept whole in the mid model.
	func trunk(p: PackedVector3Array, r0: float, r1: float, sides: int, color: Color) -> void:
		var colors := PackedColorArray()
		for i in p.size():
			colors.append(color * lerpf(0.9, 1.06, float(i) / (p.size() - 1)))
		b.tube(p, TreeSpecies._flared(r0, r1, p.size()), sides, colors, true)

	## A foliage mass: one closed, displaced, faceted volume turned at random, with `rim` small
	## pieces breaking its edge, each its own size, tilt and shade. `rim_flat` squashes the
	## pieces; `droop` hangs them below the mass.
	func mass(center: Vector3, radii: Vector3, rim: int, rim_flat: float, droop: float) -> void:
		var r := (radii.x + radii.z) * 0.5
		var big := r >= TreeSpecies.BIG_MASS_M
		var tone := rng.randf_range(0.9, 1.08)
		var turn := Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.RIGHT, rng.randf_range(-0.12, 0.12))
		b.mass(center, radii, lo, hi)
		b.lump(center, radii * 0.88, 8 if big else 6, 3 if big else 2, lo * tone, hi * tone, rng, 0.2, false, turn)
		for k in rim:
			var a := rng.randf() * TAU
			var d := Vector3(cos(a), rng.randf_range(-0.35, 0.55), sin(a)).normalized()
			var s := r * rng.randf_range(0.16, 0.3)
			var at := center + d * radii * 0.84 - Vector3(0, s * droop, 0)
			var t := rng.randf_range(0.82, 1.12)
			var spin := Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.FORWARD, rng.randf_range(-0.6, 0.6))
			b.lump(at, Vector3(s, s * rim_flat * (1.0 + droop), s * rng.randf_range(0.7, 1.0)), 4, 2, lo * t, hi * t, rng, 0.25, false, spin)

	## A cypress plate: wide, thin, layered.
	func plate(center: Vector3, radii: Vector3, rim: int) -> void:
		mass(center, radii, rim, 0.5, 0.0)

	## A pine or broadleaf tuft: rounded.
	func tuft(center: Vector3, radii: Vector3, rim: int) -> void:
		mass(center, radii, rim, 0.85, 0.0)

	## A blue-gum clump: elongated, hanging.
	func hang(center: Vector3, radii: Vector3, rim: int) -> void:
		mass(center, radii, rim, 0.9, 0.6)
