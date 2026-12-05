class_name TreeLodPlan
extends RefCounted
## Which tree model is drawn at what distance. Trees are grouped in square tiles and the engine
## switches a whole tile by the distance to its center (visibility ranges), so the ranges here are
## per tile center and the guarantees are per tree:
##   NEAR  full outlined model, 125 m tiles, tile centers within NEAR_END_M
##   MID   cheap two-mass model, the same tiles, from NEAR_END_M to MID_END_M (never both)
##   FAR   one generic crown, 250 m tiles from FAR_BEGIN_M; it overlaps MID a little so that no
##         tree is ever missing at the hand-over (the far crown hides inside the mid model)

enum Lod { NEAR, MID, FAR }

const NEAR_TILE_M := 125.0
const FAR_TILE_M := 250.0
const NEAR_END_M := 150.0
const MID_END_M := 620.0
const FAR_BEGIN_M := 340.0
const FAR_END_M := 1500.0


static func tile_key(p: Vector2, tile_m: float) -> Vector2i:
	return Vector2i(floori(p.x / tile_m), floori(p.y / tile_m))


static func tile_center(key: Vector2i, tile_m: float) -> Vector2:
	return (Vector2(key) + Vector2(0.5, 0.5)) * tile_m


## [begin, end] tile-center distance for a level, as the engine's visibility range.
static func range_m(lod: int) -> Vector2:
	match lod:
		Lod.NEAR:
			return Vector2(0.0, NEAR_END_M)
		Lod.MID:
			return Vector2(NEAR_END_M, MID_END_M)
	return Vector2(FAR_BEGIN_M, FAR_END_M)


static func tile_m(lod: int) -> float:
	return FAR_TILE_M if lod == Lod.FAR else NEAR_TILE_M


## Distance within which every tree is drawn at one level or another.
static func reach_m() -> float:
	return FAR_END_M - FAR_TILE_M * sqrt(0.5)


## The levels drawn for a tree at `tree` seen from `cam` (both on the ground plane).
static func lods_drawn(tree: Vector2, cam: Vector2) -> Array[int]:
	var out: Array[int] = []
	for lod: int in [Lod.NEAR, Lod.MID, Lod.FAR]:
		var size := tile_m(lod)
		var d := tile_center(tile_key(tree, size), size).distance_to(cam)
		var r := range_m(lod)
		if d >= r.x and d < r.y:
			out.append(lod)
	return out
