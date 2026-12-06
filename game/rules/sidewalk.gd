class_name Sidewalk
extends RefCounted
## Sidewalks along a street, by rule: on each side, the strip in front of the building line (where the
## fronts typically stand), a standard San Francisco sidewalk wide but never over the roadway (the road's
## width from the data, which covers the travel lanes; asphalt between is the parking lane), with a curb
## at its street edge and driveway cuts where garages meet it. The city build can run the same plan for every
## street from roads.json widths and footprint fronts; the review scene meshes it (SidewalkMesh).
##   plan -> {sides: [{side (1 right, -1 left of travel), curb, back (PackedVector2Array, one point per
##            center point), cuts (Vector2 along-street spans, meters from the line's start)}]}

const FLARE_M := 0.9            # a driveway cut widens this much past each side of the garage door
const MIN_WIDTH_M := 1.0        # narrower than this, the buildings stand at the curb: no sidewalk
const STANDARD_WIDTH_M := 3.0   # a side with no buildings to measure gets this width
const TYPICAL_WALK_M := 4.5     # San Francisco's usual sidewalk (15 ft), building line to curb
const FRONT_REACH_M := 15.0     # a front this far past the roadway edge belongs to a setback, not the line


## center: the street's center line; road_half_w: half the roadway width; lines: building line distance
## from the center line (x right, y left); driveways: [[door end, door end]] in the plane.
static func plan(center: PackedVector2Array, road_half_w: float, lines: Vector2, driveways: Array) -> Dictionary:
	var sides := []
	for side: int in [1, -1]:
		var line := lines.x if side == 1 else lines.y
		if line - road_half_w < MIN_WIDTH_M:
			continue
		var curb := maxf(road_half_w, line - TYPICAL_WALK_M)
		var cuts: Array[Vector2] = []
		for dw: Array in driveways:
			var a := _station(center, dw[0])
			var b := _station(center, dw[1])
			if signf(a.y) != side:
				continue
			cuts.append(Vector2(minf(a.x, b.x) - FLARE_M, maxf(a.x, b.x) + FLARE_M))
		sides.append({"side": side, "curb": _offset(center, curb * side), "back": _offset(center, line * side),
			"cuts": _merged(cuts)})
	return {"sides": sides}


## The typical (median) distance of the building fronts from the center line on each side (x right, y
## left); fronts set far back are left out, and a side with none gets the standard width.
static func building_lines(center: PackedVector2Array, fronts: PackedVector2Array, road_half_w: float) -> Vector2:
	var right: Array[float] = []
	var left: Array[float] = []
	for p in fronts:
		var s := _station(center, p)
		var dist := absf(s.y)
		if dist < road_half_w or dist > road_half_w + FRONT_REACH_M:
			continue
		(right if s.y > 0.0 else left).append(dist)
	return Vector2(_median(right, road_half_w + STANDARD_WIDTH_M), _median(left, road_half_w + STANDARD_WIDTH_M))


## (meters along the line to p's foot, signed distance: positive to the right of travel).
static func _station(center: PackedVector2Array, p: Vector2) -> Vector2:
	var best := Vector2(0.0, INF)
	var run := 0.0
	for i in center.size() - 1:
		var a := center[i]
		var b := center[i + 1]
		var seg := b - a
		var len := seg.length()
		var t := clampf((p - a).dot(seg) / (len * len), 0.0, 1.0)
		var foot := a + seg * t
		var d := p.distance_to(foot)
		if d < absf(best.y):
			var right := Vector2(-seg.y, seg.x) / len
			best = Vector2(run + t * len, d * signf((p - foot).dot(right) + 1e-9))
		run += len
	return best


static func _offset(center: PackedVector2Array, dist: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in center.size():
		var t := (center[mini(i + 1, center.size() - 1)] - center[maxi(i - 1, 0)]).normalized()
		out.append(center[i] + Vector2(-t.y, t.x) * dist)
	return out


static func _merged(cuts: Array[Vector2]) -> Array[Vector2]:
	cuts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array[Vector2] = []
	for c in cuts:
		if not out.is_empty() and c.x <= out[-1].y:
			out[-1].y = maxf(out[-1].y, c.y)
		else:
			out.append(c)
	return out


static func _median(values: Array[float], fallback: float) -> float:
	if values.is_empty():
		return fallback
	values.sort()
	var n := values.size()
	return values[n / 2] if n % 2 == 1 else (values[n / 2 - 1] + values[n / 2]) * 0.5
