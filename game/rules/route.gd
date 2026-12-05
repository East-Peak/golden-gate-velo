class_name Route
extends RefCounted
## The roads, the marked loop and the ground types, queried by position. Pure data and lookups:
## nearest road point (back to the road, off-road detection), progress along the loop (lap gates),
## and what surface a point is on. Spatial hashes keep every query cheap.

const AREA_CELL_M := 3.0

var roads: Array = []
var drops: Array = []
var _route_pts: PackedVector3Array
var _cum: PackedFloat64Array
var _road_index := SegmentIndex.new()
var _route_index := SegmentIndex.new()
var _areas: AreaGrid
var _max_half_width: float = 0.0


static func load_dir(dir: String) -> Route:
	var meta: Variant = _read_json(dir.path_join("meta.json"))
	var roads_: Variant = _read_json(dir.path_join("roads.json"))
	var route: Variant = _read_json(dir.path_join("route.json"))
	var areas: Variant = _read_json(dir.path_join("areas.json"))
	if not (meta is Dictionary and roads_ is Array and route is Dictionary and areas is Array):
		return null
	var g: Dictionary = meta.grid
	var bounds := Rect2(g.x0, g.z0, (g.cols - 1) * g.spacing_m, (g.rows - 1) * g.spacing_m)
	return from_data(roads_, route, areas, bounds)


static func from_data(roads_: Array, route: Dictionary, areas: Array, bounds: Rect2) -> Route:
	var r := Route.new()
	r.roads = roads_
	r.drops = route.get("drops", [])
	for road in roads_:
		r._max_half_width = maxf(r._max_half_width, float(road.width_m) * 0.5)
	for i in roads_.size():
		var pts := PackedVector2Array()
		var ys := PackedFloat32Array()
		for p in roads_[i].points:
			pts.append(Vector2(p[0], p[2]))
			ys.append(p[1])
		r._road_index.add_polyline(i, pts, ys)
	var flat := PackedVector2Array()
	for p in route.points:
		r._route_pts.append(Vector3(p[0], p[1], p[2]))
		flat.append(Vector2(p[0], p[2]))
	r._route_index.add_polyline(0, flat)
	r._cum = PackedFloat64Array(route.cum_dist)
	r._areas = AreaGrid.new(bounds, AREA_CELL_M, areas)
	return r


func length() -> float:
	return _cum[_cum.size() - 1]


func nearest_road(x: float, z: float, max_dist: float = INF) -> RoadHit:
	var n := _road_index.nearest(Vector2(x, z), max_dist)
	return null if n.is_empty() else _hit(n)


## The road whose edge is nearest (smallest distance minus half-width, negative when inside it),
## among every road close enough to matter; null when none is. A wide road further from its
## centerline can be nearer the point than a narrow one, which nearest_road would pick.
func road_edge_hit(x: float, z: float) -> RoadHit:
	var best: RoadHit = null
	for n in _road_index.within(Vector2(x, z), _max_half_width):
		var hit := _hit(n)
		if best == null or hit.dist - hit.half_width < best.dist - best.half_width:
			best = hit
	return best


func _hit(n: Dictionary) -> RoadHit:
	var road: Dictionary = roads[n.owner]
	var s: int = n.segment
	var a := _road_index.seg_a[s]
	var b := _road_index.seg_b[s]
	var hit := RoadHit.new()
	hit.road_id = road.id
	hit.x = n.point.x
	hit.z = n.point.y
	hit.y = lerpf(_road_index.seg_ya[s], _road_index.seg_yb[s], n.t)
	hit.dist = n.dist
	hit.heading = atan2(b.x - a.x, -(b.y - a.y))
	hit.half_width = float(road.width_m) * 0.5
	return hit


## Distance along the loop of the point on it nearest to (x, z).
func route_progress(x: float, z: float) -> float:
	var n := _route_index.nearest(Vector2(x, z))
	var s: int = n.segment
	return _cum[s] + n.t * (_cum[s + 1] - _cum[s])


## Straight-line distance from (x, z) to the marked loop.
func route_distance(x: float, z: float) -> float:
	return _route_index.nearest(Vector2(x, z)).dist


func point_at(dist: float) -> Vector3:
	var d := fposmod(dist, length())
	var i := clampi(_cum.bsearch(d, false) - 1, 0, _route_pts.size() - 2)
	var t := (d - _cum[i]) / (_cum[i + 1] - _cum[i])
	return _route_pts[i].lerp(_route_pts[i + 1], t)


func heading_at(dist: float) -> float:
	var d := fposmod(dist, length())
	var i := clampi(_cum.bsearch(d, false) - 1, 0, _route_pts.size() - 2)
	var a := _route_pts[i]
	var b := _route_pts[i + 1]
	return atan2(b.x - a.x, -(b.z - a.z))


func surface_at(x: float, z: float) -> Surface.Kind:
	var hit := road_edge_hit(x, z)
	if hit != null and hit.dist <= hit.half_width:
		return Surface.Kind.PAVED
	return _areas.kind_at(x, z)


## Ground type from areas only, ignoring roads (what the terrain color is painted from).
func area_kind_at(x: float, z: float) -> Surface.Kind:
	return _areas.kind_at(x, z)


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))
