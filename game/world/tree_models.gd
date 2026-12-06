class_name TreeModels
extends RefCounted
## The tree models, built in code: a branch skeleton with foliage masses of small pieces (TreeSpecies says
## how each species grows; TreeMeshBuilder makes the geometry). Kinds: Monterey cypress, Monterey
## pine, blue-gum eucalyptus, a small broadleaf street tree, a shrub and coast live oak. Kinds are
## only ever appended: Forest maps the data's kind names to these numbers.
##
## Sizes and variants (the contract with Forest): each kind comes in one to three size variants,
## smallest first, because a young tree is a different shape from a mature one, not a small copy.
## VARIANTS[kind][v] = [height m, crown width m, crown base as a share of the height]; every model
## is built at exactly that height and crown width. Place an instance by asking variant_for(kind,
## height, crown) (the variant needing the least stretch), drawing variant_mesh(kind, v, lod) and
## scaling it by instance_scale(kind, v, height, crown) (x/z, y). The models still look right
## stretched 0.6x to 1.5x. mesh(kind, lod) is the default variant, about the size the old scatter
## expects. Some kinds also come in several shapes per size (shapes(kind), SHAPES_PER_VARIANT), so a
## row of street trees is not one tree repeated: Forest draws variant_mesh(kind, v, lod,
## shape_for(kind, position)).
##
## Three levels of detail (TreeLodPlan says where each is drawn):
##   NEAR  the full model (trunks outlined), for the first ~150 m: 600 to 1500 triangles (shrub 240)
##   MID   the stems, crown skins redrawn coarse and other foliage merged into a few lumps, at
##         most MID_MAX_TRIS triangles; one shape per size variant
##   FAR   one crown mesh per kind and variant (far_mesh_for; far_mesh() is a generic one),
##         shaped and colored per instance (far_scale_for, far_color)
## Instanced meshes carry their color in UV (r, g) and UV2.x (b) and no vertex COLOR: the engine
## multiplies the instance color with it, which squared the tint and turned shaded foliage black.
## The instance color is a tint. UV2.y is 1 on foliage, 0 on bark.
## All meshes carry smooth normals in CUSTOM0 for the outline hull.

enum Kind { CYPRESS, PINE, EUCALYPTUS, STREET, SHRUB, OAK }

const VARIANTS := {
	Kind.CYPRESS: [[9.0, 5.5, 0.03], [15.0, 15.0, 0.33], [24.0, 13.0, 0.55]],
	Kind.PINE: [[9.0, 5.5, 0.18], [24.0, 12.0, 0.42]],
	Kind.EUCALYPTUS: [[14.0, 5.0, 0.2], [34.0, 11.0, 0.43]],
	Kind.STREET: [[5.0, 4.2, 0.33], [8.0, 5.5, 0.33], [12.0, 6.5, 0.33]],
	Kind.SHRUB: [[2.0, 2.6, 0.05]],
	Kind.OAK: [[8.0, 11.0, 0.25], [12.0, 16.0, 0.25]],
}
const DEFAULT_VARIANT := {Kind.CYPRESS: 2, Kind.PINE: 1, Kind.EUCALYPTUS: 1, Kind.STREET: 1, Kind.SHRUB: 0, Kind.OAK: 0}
## Shapes per size variant; a kind not listed has one.
const SHAPES_PER_VARIANT := {Kind.STREET: 3}
## [shadow side, sunlit top] foliage per kind, sRGB.
const CANOPY := {
	Kind.CYPRESS: [Color(0.12, 0.21, 0.13), Color(0.23, 0.33, 0.18)],
	Kind.PINE: [Color(0.23, 0.31, 0.14), Color(0.48, 0.53, 0.23)],
	Kind.EUCALYPTUS: [Color(0.28, 0.34, 0.30), Color(0.50, 0.57, 0.47)],
	Kind.STREET: [Color(0.19, 0.30, 0.15), Color(0.38, 0.48, 0.25)],
	Kind.SHRUB: [Color(0.24, 0.31, 0.17), Color(0.44, 0.50, 0.27)],
	Kind.OAK: [Color(0.12, 0.19, 0.10), Color(0.29, 0.37, 0.17)],
}
const NEAR_MAX_TRIS := 1500
const MID_MAX_TRIS := 120
const MID_LUMPS := {Kind.CYPRESS: 5, Kind.PINE: 5, Kind.EUCALYPTUS: 5, Kind.SHRUB: 1}  # foliage lumps in a mid model; skin crowns have none
const FAR_SHADE_LOW := 0.7  # the far mesh's gray at its foot (1 at its top)
const FAR_TONE := 0.42  # where between shadow and sunlit canopy the far crown sits
const FAR_CROWN_BASE := 0.3  # the generic far mesh's crown spans this share of the height to the top

static var _cache := {}


static func mesh(kind: int, lod: int) -> ArrayMesh:
	return variant_mesh(kind, DEFAULT_VARIANT[kind], lod)


## The mesh for a tree of this measured height (and crown width, if known; <= 0 when not).
static func mesh_for(kind: int, lod: int, height_m: float, crown_m := -1.0) -> ArrayMesh:
	return variant_mesh(kind, variant_for(kind, height_m, crown_m), lod)


static func variant_mesh(kind: int, variant: int, lod: int, shape := 0) -> ArrayMesh:
	var key := "%d_%d_%d_%d" % [kind, variant, shape, lod]
	if not _cache.has(key):
		_build(kind, variant, shape)
	return _cache[key]


## How many shapes each size variant of `kind` comes in.
static func shapes(kind: int) -> int:
	return SHAPES_PER_VARIANT.get(kind, 1)


## The shape for a tree at ground position `p` (x, z): stable for that tree, mixed along a row.
static func shape_for(kind: int, p: Vector2) -> int:
	return floori(fposmod(p.x * 0.7548777 + p.y * 0.5698403, 1.0) * shapes(kind))


## The size variant whose nominal size needs the least stretch (in log terms) to reach this one.
static func variant_for(kind: int, height_m: float, crown_m := -1.0) -> int:
	var best := 0
	var best_cost := INF
	for v in VARIANTS[kind].size():
		var size := nominal_size(kind, v)
		var cost := absf(log(height_m / size.y))
		if crown_m > 0.0:
			cost += absf(log(crown_m / size.x))
		if cost < best_cost:
			best = v
			best_cost = cost
	return best


## (crown width m, height m) a variant's meshes are built at.
static func nominal_size(kind: int, variant: int) -> Vector2:
	var row: Array = VARIANTS[kind][variant]
	return Vector2(row[1], row[0])


static func crown_base(kind: int, variant: int) -> float:
	return VARIANTS[kind][variant][2]


## Instance scale (x/z, y) that stretches a variant to the measured height and crown width.
static func instance_scale(kind: int, variant: int, height_m: float, crown_m: float) -> Vector2:
	var size := nominal_size(kind, variant)
	return Vector2(crown_m / size.x, height_m / size.y)


## The generic far mesh: a unit crown (width 1, height 1, base at FAR_CROWN_BASE), neutral gray
## shading from bottom to top; far instances are scaled and tinted to their kind.
static func far_mesh() -> ArrayMesh:
	return _far("far", FAR_CROWN_BASE)


## The far crown for one kind (and size variant, default if < 0): as far_mesh() but starting at
## that variant's crown base, so a stand of tall bare stems is not a wall of crowns down to the
## ground and a young tree's crown does not float.
static func far_mesh_for(kind: int, variant := -1) -> ArrayMesh:
	var v: int = DEFAULT_VARIANT[kind] if variant < 0 else variant
	return _far("far%d_%d" % [kind, v], crown_base(kind, v))


static func _far(key: String, base: float) -> ArrayMesh:
	if not _cache.has(key):
		var b := TreeMeshBuilder.new()
		var mid := (1.0 + base) * 0.5
		var half := (1.0 - base) * 0.5
		b.set_crown(Vector3(0, mid, 0), Vector3(0.5, half, 0.5))
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		b.lump(Vector3(0, mid, 0), Vector3(0.5, half, 0.5), 5, 2, Color(FAR_SHADE_LOW, FAR_SHADE_LOW, FAR_SHADE_LOW), Color(1.0, 1.0, 1.0), rng, 0.0)
		b.fit(1.0, 1.0)
		_cache[key] = b.to_mesh()
	return _cache[key]


## Per-instance scale (x/z, y) that turns far_mesh() or far_mesh_for(kind) into a crown of this
## measured tree: the crown width across and the top at the tree's height (scaled from the ground,
## so the exaggeration lift stays right).
static func far_scale_for(_kind: int, height_m: float, crown_m: float) -> Vector2:
	return Vector2(crown_m, height_m)


## far_scale_for the default variant at size factor `s`.
static func far_scale(kind: int, s: float) -> Vector2:
	var size := nominal_size(kind, DEFAULT_VARIANT[kind])
	return far_scale_for(kind, size.y * s, size.x * s)


## Far instance color: the kind's canopy tone as the mid model shows it at the hand-over.
static func far_color(kind: int) -> Color:
	var cols: Array = CANOPY[kind]
	return (cols[0] as Color).lerp(cols[1], FAR_TONE) * TreeMeshBuilder.MID_SHADE


static func _build(kind: int, variant: int, shape: int) -> void:
	var row: Array = VARIANTS[kind][variant]
	var near := TreeSpecies.build(kind, variant, shape, Vector3(row[0], row[1], row[2]), CANOPY[kind])
	var mid := near.merged(MID_LUMPS.get(kind, 0), 3, 5, 2)
	for b: TreeMeshBuilder in [near, mid]:
		b.fit(row[0], row[1])
	_cache["%d_%d_%d_%d" % [kind, variant, shape, TreeLodPlan.Lod.NEAR]] = near.to_mesh()
	_cache["%d_%d_%d_%d" % [kind, variant, shape, TreeLodPlan.Lod.MID]] = mid.to_mesh()
