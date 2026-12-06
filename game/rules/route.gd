class_name Route
extends RefCounted
## The roads, the marked loop and the ground types, queried by position. Pure data and lookups:
## nearest road point (back to the road, off-road detection), progress along the loop (lap gates),
## and what surface a point is on. Spatial hashes keep every query cheap.
##
## Roads can be added and removed by id (a tiled place streams them; one copy per id). A road's
## `level` is ground (the default), bridge or tunnel; ground roads and the terrain are one surface,
## so the ground queries (nearest_road, road_edge_hit, surface_at) see only rideable ground roads,
## while bridges and tunnels are found with structures_within. A road with `rideable` false is kept
## for drawing only. `joins` lists [point index, node id] where a road shares a node with another.
## A place without a loop (tiled) has no lap; its start comes from set_start.

const AREA_CELL_M := 3.0

var roads: Array = []
var drops: Array = []
var _route_pts: PackedVector3Array
var _cum: PackedFloat64Array
var _road_index := SegmentIndex.new()  # rideable ground roads
var _structure_index := SegmentIndex.new()  # rideable bridges and tunnels
var _route_index := SegmentIndex.new()
var _areas: AreaGrid
var _max_half_width: float = 0.0
var _slots: Array = []  # owner number -> road, or null once removed
var _free_slots: Array[int] = []
var _owner_of := {}  # road id -> owner number
var _node_roads := {}  # node id -> road ids that pass through it
var cover: TiledCover  # a tiled place's ground cover (the areas are empty there); null otherwise
var _start := Vector3.ZERO
var _start_heading := 0.0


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
	r.drops = route.get("drops", [])
	for road in roads_:
		r.add_road(road)
	var flat := PackedVector2Array()
	for p in route.get("points", []):
		r._route_pts.append(Vector3(p[0], p[1], p[2]))
		flat.append(Vector2(p[0], p[2]))
	r._route_index.add_polyline(0, flat)
	r._cum = PackedFloat64Array(route.get("cum_dist", []))
	r._areas = AreaGrid.new(bounds, AREA_CELL_M, areas)
	if r.has_loop():
		r.set_start(r.point_at(0.0), r.heading_at(0.0))
	return r


## Adds a road unless one with its id is here already.
func add_road(road: Dictionary) -> void:
	var id := str(road.id)
	if _owner_of.has(id):
		return
	var owner := _slots.size()
	if _free_slots.is_empty():
		_slots.append(road)
	else:
		owner = _free_slots.pop_back()
		_slots[owner] = road
	_owner_of[id] = owner
	roads.append(road)
	for j in road.get("joins", []):
		var node := int(j[1])
		if not _node_roads.has(node):
			_node_roads[node] = []
		_node_roads[node].append(id)
	if not road.get("rideable", true):
		return
	_max_half_width = maxf(_max_half_width, float(road.width_m) * 0.5)
	var pts := PackedVector2Array()
	var ys := PackedFloat32Array()
	for p in road.points:
		pts.append(Vector2(p[0], p[2]))
		ys.append(p[1])
	(_road_index if level_of(road) == "ground" else _structure_index).add_polyline(owner, pts, ys)


func remove_road(id: String) -> void:
	if not _owner_of.has(id):
		return
	var owner: int = _owner_of[id]
	var road: Dictionary = _slots[owner]
	_road_index.remove_owner(owner)
	_structure_index.remove_owner(owner)
	for j in road.get("joins", []):
		var list: Array = _node_roads.get(int(j[1]), [])
		list.erase(id)
		if list.is_empty():
			_node_roads.erase(int(j[1]))
	roads.erase(road)
	_slots[owner] = null
	_free_slots.append(owner)
	_owner_of.erase(id)


func has_road(id: String) -> bool:
	return _owner_of.has(id)


## The road with this id ({} if it is not here).
func road(id: String) -> Dictionary:
	return _slots[_owner_of[id]] if _owner_of.has(id) else {}


## Ids of the roads through an OpenStreetMap node.
func roads_at_node(node: int) -> Array:
	return _node_roads.get(node, [])


static func level_of(road: Dictionary) -> String:
	return str(road.get("level", "ground"))


func has_loop() -> bool:
	return _cum.size() >= 2


func set_start(point: Vector3, heading: float) -> void:
	_start = point
	_start_heading = heading


## Where a ride begins and where "back to the road" falls back to: the loop start, or the place's start.
func start_point() -> Vector3:
	return _start


func start_heading() -> float:
	return _start_heading


func length() -> float:
	return _cum[_cum.size() - 1] if has_loop() else 0.0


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


## The road a start at (x, z) is on, to face along: the one it lies deepest inside (a path
## crossing a street gives way to the street), else the nearest; null when there is no road.
func start_hit(x: float, z: float) -> RoadHit:
	var hit := road_edge_hit(x, z)
	return hit if hit != null else nearest_road(x, z)


## One hit per bridge or tunnel road within radius of (x, z): the nearest point of each.
func structures_within(x: float, z: float, radius: float) -> Array[RoadHit]:
	var best := {}  # owner -> nearest segment dictionary
	for n in _structure_index.within(Vector2(x, z), radius):
		if not best.has(n.owner) or n.dist < best[n.owner].dist:
			best[n.owner] = n
	var out: Array[RoadHit] = []
	for owner in best:
		out.append(_hit(best[owner], _structure_index))
	return out


func _hit(n: Dictionary, index: SegmentIndex = _road_index) -> RoadHit:
	var road: Dictionary = _slots[n.owner]
	var s: int = n.segment
	var a := index.seg_a[s]
	var b := index.seg_b[s]
	var hit := RoadHit.new()
	hit.road_id = road.id
	hit.x = n.point.x
	hit.z = n.point.y
	hit.y = lerpf(index.seg_ya[s], index.seg_yb[s], n.t)
	hit.dist = n.dist
	hit.heading = atan2(b.x - a.x, -(b.y - a.y))
	hit.half_width = float(road.width_m) * 0.5
	hit.level = level_of(road)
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
	return area_kind_at(x, z)


## Ground type from areas (or a tiled place's cover) only, ignoring roads.
func area_kind_at(x: float, z: float) -> Surface.Kind:
	return cover.kind_at(x, z) if cover != null else _areas.kind_at(x, z)


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))
