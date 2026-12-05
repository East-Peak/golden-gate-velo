class_name LodPlan
extends RefCounted
## Which grid step a terrain chunk is drawn at: full 3 m detail near the loop and wherever a real
## road crosses, coarser (6 m, 12 m) in the distance. Chunks are drawn in blocks of GROUP_CHUNKS
## squared (one mesh per block and level, to keep the draw count down); seen from beyond
## DETAIL_VIEW_END_M (block center to camera) every chunk of a block drops to the coarse far-view step.

const FULL_DETAIL_M := 160.0
const HALF_DETAIL_M := 650.0
const FAR_VIEW_STEP := 4
const GROUP_CHUNKS := 3
const DETAIL_VIEW_END_M := 640.0


static func step_for(distance_to_route_m: float, has_main_road: bool) -> int:
	if has_main_road or distance_to_route_m <= FULL_DETAIL_M:
		return 1
	return 2 if distance_to_route_m <= HALF_DETAIL_M else 4


## Largest step not above `wanted` that divides both chunk dimensions (in cells).
static func fit_step(wanted: int, cells_x: int, cells_z: int) -> int:
	var s := wanted
	while s > 1 and (cells_x % s != 0 or cells_z % s != 0):
		s -= 1
	return s


## The step for a chunk seen from far away.
static func far_view_step(cells_x: int, cells_z: int) -> int:
	return fit_step(FAR_VIEW_STEP, cells_x, cells_z)


## The block a chunk (column, row) is drawn with.
static func group_key(chunk_col: int, chunk_row: int) -> Vector2i:
	return Vector2i(chunk_col / GROUP_CHUNKS, chunk_row / GROUP_CHUNKS)


## Center to corner of a full block, in meters.
static func group_half_diagonal_m(chunk_cells: int, spacing_m: float) -> float:
	return GROUP_CHUNKS * chunk_cells * spacing_m * 0.5 * sqrt(2.0)
