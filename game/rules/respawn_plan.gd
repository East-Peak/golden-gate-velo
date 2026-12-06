class_name RespawnPlan
extends RefCounted
## Where "back to the road" may put the rider, best first, as {x, z, heading}: the nearest road's
## right-hand lane, then its centerline, then the same pair at points stepping out along that road
## both ways (if that road offers nothing, the nearest road to points stepping in toward the map's
## middle), and last the route's start (the loop start, or a tiled place's start), which is known to be good. Only rideable ground is offered
## (inside the map with a margin, not water), facing the way the rider was going unless that runs
## off the map or into water within LOOK_AHEAD_M; the scene picks the first one clear of buildings.

const EDGE_MARGIN_M := 25.0  # a spot this close to the map's edge is not offered
const LOOK_AHEAD_M := 40.0  # a rider is turned around if this far ahead along the road is off the map or water
const STEP_M := 6.0
const MAX_STEPS := 10  # out to 60 m along the road each way
const INWARD_STEP_M := 15.0  # if the nearest road offers nothing (it hugs the map's edge), look inward
const INWARD_STEPS := 10
const SEA_LEVEL_Y := 0.2  # unpaved ground at or below this is the bay


static func candidates(route: Route, hf: HeightField, x: float, z: float, heading: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var w := (hf.cols - 1) * hf.spacing
	var h := (hf.rows - 1) * hf.spacing
	var p := Vector2(clampf(x, hf.x0, hf.x0 + w), clampf(z, hf.z0, hf.z0 + h))
	var inward := (Vector2(hf.x0 + w * 0.5, hf.z0 + h * 0.5) - p).normalized()
	for k in INWARD_STEPS + 1:
		if not out.is_empty():
			break
		var seed := p + inward * INWARD_STEP_M * k
		_along_road(out, route, hf, route.nearest_road(seed.x, seed.y), heading)
	var start := route.start_point()
	var start_heading := route.start_heading()
	var lane := Lane.right_lane_point(start.x, start.z, start_heading, _half_width(route, start.x, start.z))
	out.append({"x": lane.x, "z": lane.y, "heading": start_heading})
	return out


## Rideable ground: inside the map (by margin meters) and not water or the bay.
static func rideable(route: Route, hf: HeightField, x: float, z: float, margin: float = 0.0) -> bool:
	var w := (hf.cols - 1) * hf.spacing
	var h := (hf.rows - 1) * hf.spacing
	if x < hf.x0 + margin or z < hf.z0 + margin or x > hf.x0 + w - margin or z > hf.z0 + h - margin:
		return false
	var surface := route.surface_at(x, z)
	if Surface.is_paved(surface):
		return true
	return surface != Surface.Kind.WATER and hf.height_at(x, z) > SEA_LEVEL_Y


## The road at hit and points stepping out along it both ways.
static func _along_road(out: Array[Dictionary], route: Route, hf: HeightField, hit: RoadHit, heading: float) -> void:
	if hit == null:
		return
	var along := Vector2(sin(hit.heading), -cos(hit.heading))
	for k in MAX_STEPS * 2 + 1:
		var d := STEP_M * ceilf(k / 2.0) * (1.0 if k % 2 == 1 else -1.0)
		var p := Vector2(hit.x, hit.z) + along * d
		_offer(out, route, hf, route.nearest_road(p.x, p.y) if d != 0.0 else hit, heading)


static func _offer(out: Array[Dictionary], route: Route, hf: HeightField, hit: RoadHit, rider_heading: float) -> void:
	if hit == null:
		return
	var heading := hit.heading
	if cos(heading - rider_heading) < 0.0:
		heading += PI
	var ahead := Vector2(hit.x, hit.z) + Vector2(sin(heading), -cos(heading)) * LOOK_AHEAD_M
	if not rideable(route, hf, ahead.x, ahead.y):
		heading += PI
	heading = wrapf(heading, -PI, PI)
	var lane := Lane.right_lane_point(hit.x, hit.z, heading, hit.half_width)
	for p in [lane, Vector2(hit.x, hit.z)]:
		if rideable(route, hf, p.x, p.y, EDGE_MARGIN_M):
			out.append({"x": p.x, "z": p.y, "heading": heading})


static func _half_width(route: Route, x: float, z: float) -> float:
	var hit := route.nearest_road(x, z)
	return hit.half_width if hit != null else 0.0
