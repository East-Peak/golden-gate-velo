class_name RoadSurface
extends RefCounted
## Which one surface the bike is on, and where that surface is. The ground (terrain, with the
## ground-level roads flattened into it) is one free surface. A bridge or tunnel road is its own
## surface: the bike rides its y (along the road; level across it), not the terrain, and cannot
## leave it sideways (it is held EDGE_MARGIN_M inside the deck or wall). The bike changes surface
## only at a node two roads share (a join): once it has passed the node heading into the other
## road, is within that road's width and no nearer the one it is on, and the two surfaces meet
## within STEP_M there. At a node that ends the bridge or tunnel it is on, it comes off there once
## past the end, whichever way it then turns, and never before; and it never boards a bridge or
## tunnel while beyond either of its ends.

const JOIN_RADIUS_M := 8.0  # a join is considered while the bike is this close to its node
const EDGE_MARGIN_M := 0.5
const STEP_M := 1.0
const ALIGN := 0.5  # cosine: heading at least this much into the other road


class Hit:
	var road_id: String = ""  # "" on the ground
	var level: String = "ground"
	var x: float  # where the bike is allowed to be (moved in from an edge when held)
	var z: float
	var y: float
	var grade: float
	var kind: Surface.Kind = Surface.Kind.PAVED
	var held: bool = false


var road_id := ""


## Back on the ground, or on the bridge or tunnel road `id` (a start inside a structure).
func reset(id: String = "") -> void:
	road_id = id


## Advances the choice of surface for the bike at (x, z) heading `heading`, and reports it.
func update(route: Route, hf: HeightField, x: float, z: float, heading: float) -> Hit:
	if road_id != "" and not route.has_road(road_id):
		road_id = ""
	var fwd := Vector2(sin(heading), -cos(heading))
	var p := Vector2(x, z)
	var next: Variant = _switch(route, hf, p, fwd)
	if next != null:
		road_id = next
	if road_id == "":
		return _ground(route, hf, x, z, heading)
	return _on_road(route.road(road_id), p, heading)


## The road id to change to ("" for the ground), or null to stay.
func _switch(route: Route, hf: HeightField, p: Vector2, fwd: Vector2) -> Variant:
	var cur_y := hf.height_at(p.x, p.y)
	var cur_dist := INF  # on the ground the distances are not compared
	var nodes := {}  # node id -> its position
	var ends := {}  # node id -> true where it ends the structure the bike is on
	if road_id != "":
		var r := route.road(road_id)
		var proj := project(r, p)
		cur_y = proj.y
		cur_dist = proj.dist
		_near_joins(r, p, nodes)
		for node: int in nodes:
			var end := _end_at(r, node)
			if end >= 0:
				ends[node] = past_end(r, end, p)
	else:
		for hit in route.structures_within(p.x, p.y, JOIN_RADIUS_M + 30.0):
			_near_joins(route.road(hit.road_id), p, nodes)
	for node: int in nodes:
		var ids: Array = route.roads_at_node(node)
		if road_id == "" and not ids.any(func(id: String) -> bool: return _is_ground(route.road(id))):
			continue  # a node only structures share is not a way up from the ground
		for id: String in ids:
			if id == road_id:
				continue
			var c := route.road(id)
			var ground := _is_ground(c)
			if not c.get("rideable", true) or (ground and road_id == ""):
				continue
			if ends.has(node):
				if not ends[node]:
					continue
			elif not _passed_into(c, node, p, fwd):
				continue
			if not ground and (past_end(c, 0, p) or past_end(c, c.points.size() - 1, p)):
				continue  # beyond the structure's own ends: it is not under or over the bike there
			var proj := project(c, p)
			if (proj.dist > cur_dist and not ends.has(node)) or (not ground and proj.dist > float(c.width_m) * 0.5):
				continue
			if not ground and absf(proj.y - cur_y) > STEP_M:
				continue
			return "" if ground else id
	return null


## The road's point index (0 or last) where `node` ends it, or -1.
static func _end_at(road: Dictionary, node: int) -> int:
	var last: int = road.points.size() - 1
	for j in road.get("joins", []):
		if int(j[1]) == node and (int(j[0]) == 0 or int(j[0]) == last):
			return int(j[0])
	return -1


## Whether p lies past the road's end at point index `end`: judged on the road's segment nearest p
## (a road that turns back on itself has no single "beyond" for either end).
static func past_end(road: Dictionary, end: int, p: Vector2) -> bool:
	return past_end_m(road, end, p) > 0.0


## Signed meters p lies past the end at point index `end` (negative short of it), along that end's
## segment, when that segment is the road's nearest to p; -INF when another segment is nearer.
static func past_end_m(road: Dictionary, end: int, p: Vector2) -> float:
	var near := project(road, p)
	var last: int = road.points.size() - 1
	if not near.has("segment") or near.segment != (0 if end == 0 else last - 1):
		return -INF
	var pts: Array = road.points
	var inner := 1 if end == 0 else end - 1
	var at := Vector2(pts[end][0], pts[end][2])
	var out := (at - Vector2(pts[inner][0], pts[inner][2])).normalized()
	return (p - at).dot(out)


static func _is_ground(road: Dictionary) -> bool:
	return Route.level_of(road) == "ground" and road.get("rideable", true)


static func _near_joins(road: Dictionary, p: Vector2, into: Dictionary) -> void:
	for j in road.get("joins", []):
		var pt: Array = road.points[int(j[0])]
		var at := Vector2(pt[0], pt[2])
		if at.distance_to(p) <= JOIN_RADIUS_M:
			into[int(j[1])] = at


## Whether a rider at p heading fwd has gone past the node into road c: heading along c away from
## the node, and on c's side of it.
static func _passed_into(c: Dictionary, node: int, p: Vector2, fwd: Vector2) -> bool:
	var pts: Array = c.points
	for j in c.get("joins", []):
		if int(j[1]) != node:
			continue
		var i := int(j[0])
		var at := Vector2(pts[i][0], pts[i][2])
		for k in [i - 1, i + 1]:
			if k >= 0 and k < pts.size():
				var away := (Vector2(pts[k][0], pts[k][2]) - at).normalized()
				if away.dot(fwd) >= ALIGN and away.dot(p - at) >= 0.0:
					return true
	return false


func _ground(route: Route, hf: HeightField, x: float, z: float, heading: float) -> Hit:
	var h := Hit.new()
	h.x = x
	h.z = z
	h.y = hf.height_at(x, z)
	h.grade = hf.grade_along(x, z, heading)
	h.kind = route.surface_at(x, z)
	return h


func _on_road(road: Dictionary, p: Vector2, heading: float) -> Hit:
	var proj := project(road, p)
	var h := Hit.new()
	h.road_id = road_id
	h.level = Route.level_of(road)
	h.y = proj.y
	var along: Vector2 = proj.dir
	h.grade = proj.slope * along.dot(Vector2(sin(heading), -cos(heading)))
	var inside := float(road.width_m) * 0.5 - EDGE_MARGIN_M
	var at := p
	if proj.dist > inside:
		at = proj.point + (p - proj.point).normalized() * inside
		h.held = true
	h.x = at.x
	h.z = at.y
	return h


## Nearest point of a road's centerline to p: {point, y, dist, dir (unit, along the road), slope,
## segment (its first point's index), t (how far along it)}.
static func project(road: Dictionary, p: Vector2) -> Dictionary:
	var pts: Array = road.points
	var best := {"dist": INF}
	for i in pts.size() - 1:
		var a := Vector2(pts[i][0], pts[i][2])
		var b := Vector2(pts[i + 1][0], pts[i + 1][2])
		var ab := b - a
		var len_sq := ab.length_squared()
		if len_sq < 0.000001:
			continue
		var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
		var q := a + ab * t
		var d := p.distance_to(q)
		if d < best.dist:
			var ya := float(pts[i][1])
			var yb := float(pts[i + 1][1])
			best = {"point": q, "y": lerpf(ya, yb, t), "dist": d, "dir": ab.normalized(), "slope": (yb - ya) / sqrt(len_sq), "segment": i, "t": t}
	return best
