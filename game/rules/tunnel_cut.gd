class_name TunnelCut
extends RefCounted
## Where the ground is not drawn because a tunnel is there: inside a tunnel road's corridor (its
## width, between its two mouths), wherever the ground lies below the bore's ceiling (TunnelRoof:
## the clear height over the floor, lowered under thin ground). That opens the mouth where the road
## goes into the hill and leaves the hill (and the streets on it) over the bore. In front of a mouth,
## inside the width, the ground is also cut down to the mouth's apron (TunnelApron). margin() measures how far a ground point lies outside that cut, so
## the terrain can be clipped exactly along the walls, the mouths and the roof line.

const WALL_M := 0.4  # a tube's wall, roof and floor thickness, inside the corridor (under the rider's edge margin)
const NEAR_M := 30.0  # tunnel segments looked at around a point (wider than any half width)
const FAR_M := 1000.0

var _index := SegmentIndex.new()
var _half := {}  # owner -> half width
var _roads := {}  # owner -> its tunnel road
var _aprons: Array[Dictionary] = []


## ground: what the ceilings are lowered under (null: none, every ceiling at its clear height) and
## what the aprons are measured on (out to apron_max_m, ground within apron_clear_m of the road).
func _init(roads: Array, clear_height_m: float, min_clear_m: float, ground: HeightField = null, apron_max_m: float = 0.0, apron_clear_m: float = 0.0) -> void:
	for i in roads.size():
		var r: Dictionary = roads[i]
		if Route.level_of(r) != "tunnel":
			continue
		var pts := PackedVector2Array()
		for p in r.points:
			pts.append(Vector2(p[0], p[2]))
		_index.add_polyline(i, pts, TunnelRoof.ceilings(r, ground, clear_height_m, min_clear_m))
		_half[i] = float(r.width_m) * 0.5
		_roads[i] = r
		for a: Dictionary in TunnelApron.of(r, ground, apron_max_m, apron_clear_m):
			if not a.is_empty():
				_aprons.append(a)


func is_empty() -> bool:
	return _half.is_empty()


## How far ground at (x, z) with height ground_y lies outside the cut: the largest of its distance
## outside the walls, above the ceiling and past a mouth; negative inside. Far from any tunnel, FAR_M.
func margin(x: float, z: float, ground_y: float) -> float:
	var f := fields(x, z, ground_y)
	return maxf(maxf(f.x, f.y), f.z)


## The three faces of the cut measured apart, for the tunnel nearest to being cut there: (distance
## outside its walls, height above its ceiling, distance past its nearer mouth); in front of a mouth,
## its apron's (distance outside its sides, depth under its floor, distance beyond its ends). The ground is cut
## where all three are negative; each is near linear over a terrain triangle, so the terrain can
## be split along each in turn. Far from any tunnel, all FAR_M.
func fields(x: float, z: float, ground_y: float) -> Vector3:
	var p := Vector2(x, z)
	var out := Vector3(FAR_M, FAR_M, FAR_M)
	var best := FAR_M
	var past := {}  # owner -> distance past its nearer mouth
	for n in _index.within(p, NEAR_M):
		var ceiling := lerpf(_index.seg_ya[n.segment], _index.seg_yb[n.segment], n.t)
		if not past.has(n.owner):
			past[n.owner] = past_mouth(_roads[n.owner], p)
		var f := Vector3(n.dist - _half[n.owner], ground_y - ceiling, past[n.owner])
		var m := maxf(maxf(f.x, f.y), f.z)
		if m < best:
			best = m
			out = f
	for a in _aprons:
		var at := TunnelApron.frame(a, p)
		var f := Vector3(absf(at.x) - float(a.half), TunnelApron.floor_at(a, at.y) - TunnelApron.SINK_M - ground_y, maxf(at.y - float(a.length), -at.y))
		var m := maxf(maxf(f.x, f.y), f.z)
		if m < best:
			best = m
			out = f
	return out


## Signed meters p lies past the tunnel's nearer mouth (negative inside), judged on its segment
## nearest p (RoadSurface.past_end_m), so a bore that turns back on itself is cut along its length.
static func past_mouth(road: Dictionary, p: Vector2) -> float:
	var last: int = road.points.size() - 1
	return maxf(maxf(RoadSurface.past_end_m(road, 0, p), RoadSurface.past_end_m(road, last, p)), -FAR_M)


## Whether p lies inside a tunnel road's bore: within its width and between its mouths.
static func inside(road: Dictionary, p: Vector2) -> bool:
	return past_mouth(road, p) <= 0.0 and RoadSurface.project(road, p).dist <= float(road.width_m) * 0.5
