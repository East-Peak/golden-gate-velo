class_name LodPlan
extends RefCounted
## Which grid step a terrain chunk is drawn at: full 3 m detail near the loop and wherever a real
## road crosses, coarser (6 m, 12 m) in the distance. Seen from beyond DETAIL_VIEW_END_M (chunk
## center to camera) every chunk drops to the coarse far-view step.

const FULL_DETAIL_M := 160.0
const HALF_DETAIL_M := 650.0
const FAR_VIEW_STEP := 4
const DETAIL_VIEW_END_M := 420.0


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
