class_name TunnelRoof
extends RefCounted
## Where a tunnel's bore ceiling is, point by point along the road: its clear height over the floor
## (the road's own clear_m, else the default), lowered where the ground over the bore is thinner
## than that plus a roof (TunnelCut.WALL_M), so the bore never shows above the ground; never lower
## than the minimum clear height (at a mouth, where the ground comes down to the floor). The ground
## is read over the centerline and both wall lines; where there is none, the clear height holds.


static func clear_of(road: Dictionary, default_clear_m: float) -> float:
	return float(road.get("clear_m", default_clear_m))


## The bore ceiling's y at each point of the road.
static func ceilings(road: Dictionary, ground: HeightField, default_clear_m: float, min_clear_m: float) -> PackedFloat32Array:
	var pts: Array = road.points
	var clear := clear_of(road, default_clear_m)
	var out := PackedFloat32Array()
	for i in pts.size():
		var floor_y: float = pts[i][1]
		var room := clear
		for p in _across(road, i):
			if _has_ground(ground, p):
				room = minf(room, ground.height_at(p.x, p.y) - floor_y - TunnelCut.WALL_M)
		out.append(floor_y + clampf(room, minf(min_clear_m, clear), clear))
	return out


## How far the ground at each mouth (start, end) stands above the floor all the way across (its
## lowest across the width); 0 where it does not. The step a sill closes, so no gap shows between
## the bore's floor and the ground, and a mouth the ground is cut away from stays open.
static func mouth_steps(road: Dictionary, ground: HeightField) -> Vector2:
	var pts: Array = road.points
	var out := Vector2.ZERO
	for e in 2:
		var i := 0 if e == 0 else pts.size() - 1
		var lowest := INF
		for p in _across(road, i):
			if _has_ground(ground, p):
				lowest = minf(lowest, ground.height_at(p.x, p.y) - float(pts[i][1]))
		out[e] = maxf(lowest, 0.0) if lowest < INF else 0.0
	return out


## The centerline point i and the two wall lines beside it.
static func _across(road: Dictionary, i: int) -> Array[Vector2]:
	var pts: Array = road.points
	var a: Array = pts[maxi(i - 1, 0)]
	var b: Array = pts[mini(i + 1, pts.size() - 1)]
	var side := Vector2(b[0] - a[0], b[2] - a[2]).normalized().orthogonal() * float(road.width_m) * 0.5
	var at := Vector2(pts[i][0], pts[i][2])
	return [at, at + side, at - side]


static func _has_ground(ground: HeightField, p: Vector2) -> bool:
	if ground == null:
		return false
	if ground is TiledHeightField:
		return (ground as TiledHeightField).has_ground(p.x, p.y)
	return ground.contains(p.x, p.y)
