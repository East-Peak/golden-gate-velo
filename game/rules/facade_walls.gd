class_name FacadeWalls
extends RefCounted
## Which walls of a footprint face a street. A wall does when the road edge is close in front of it
## and stepping further out brings it closer still (a party wall beside the street does not). Walls
## shorter than MIN_WALL_M are jogs in the outline, not facades.

const MIN_WALL_M := 2.0
const PROBE_M := 0.5     # first look this far out from the wall
const STEP_M := 4.0      # then this much further
const REACH_M := 14.0    # the road edge may be this far from the wall (sidewalk, setback, small yard)
const CLOSER_M := 2.5    # the further look must be at least this much closer to the road


## Indices i of the edges pts[i] -> pts[i + 1] that face a street. road_dist(p: Vector2) -> float is
## the distance from p to the nearest road's edge (negative inside a road).
static func street_edges(pts: PackedVector2Array, road_dist: Callable) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_to(b) < MIN_WALL_M:
			continue
		var n := outward(pts, i)
		var mid := (a + b) * 0.5
		var near: float = road_dist.call(mid + n * PROBE_M)
		var far: float = road_dist.call(mid + n * (PROBE_M + STEP_M))
		if near <= REACH_M and far <= near - CLOSER_M:
			out.append(i)
	return out


## The unit normal of edge i pointing out of the footprint, whatever its winding.
static func outward(pts: PackedVector2Array, i: int) -> Vector2:
	var a := pts[i]
	var b := pts[(i + 1) % pts.size()]
	var e := (b - a).normalized()
	var n := Vector2(e.y, -e.x)
	return n if _signed_area(pts) > 0.0 else -n


static func _signed_area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		s += p.x * q.y - q.x * p.y
	return s * 0.5
