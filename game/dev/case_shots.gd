class_name CaseShots
extends RefCounted
## Where along a hard-case ride the review pictures are taken (meters along its way): around each end
## of a bridge or tunnel it rides (onto the deck, into and out of a bore), where it passes over or
## under another structure (Bush over the Stockton bore, Division under the freeway), at the top of a
## climb looking down, around the nearest four-tile corner and, with nothing else to show, at its
## seams; plus one outside view of the first of those places (a mouth, a crossing, a corner, the
## top), else of the middle. Each mark is [meters, name, kind ("saddle" or "outside"), tilt].

const AROUND_END_M: Array[float] = [-20.0, -8.0, 5.0, 20.0]
const AROUND_M: Array[float] = [-12.0, 0.0, 12.0]
const ON_ROAD_M := 0.3
const CROSS_DY_M := 3.0
const CORNER_M := 5.0
const LOOK_DOWN := -0.3
const END_CLEAR_M := 5.0  # a place this near the end is not reached before the ride stops
const ALONG_MIN_M := 400.0  # a bridge or tunnel at least this long is also shown along its length
const ALONG_EVERY_M := 150.0


static func marks(c: Dictionary, back: bool, pts: PackedVector3Array, roads: Dictionary, grid: TileGrid) -> Array:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[-1] + Vector2(pts[i].x, pts[i].z).distance_to(Vector2(pts[i - 1].x, pts[i - 1].z)))
	var out: Array = []
	var places: Array[float] = []  # meters of what the case is about, for the outside view
	var ids: Array = c.road_ids
	var was := ""
	var since := 0.0
	for i in pts.size():
		var on := _structure_under(pts[i], ids, roads)
		if on != was:
			if was != "":
				out.append_array(along_marks(since, cum[i]))
			since = cum[i]
			var name := ("into_" + on) if on != "" else ("out_of_" + was)
			for d in AROUND_END_M:
				out.append([cum[i] + d, "%s_%+03dm" % [name, int(d)], "saddle", -0.06])
			places.append(cum[i])
			was = on
	if was != "":
		out.append_array(along_marks(since, cum[-1]))
	for x in _crossings(pts, cum, ids, roads):
		places.append(x[0])
		for d in AROUND_M:
			out.append([x[0] + d, "%s_%s_%+03dm" % [x[1], x[2], int(d)], "saddle", -0.06])
	var corner: Dictionary = c.get("nearest_tile_corner", {})
	if not corner.is_empty() and float(corner.distance_m) < CORNER_M:
		var at := _nearest(pts, cum, Vector2(corner.x, corner.z))
		places.append(at)
		for d in AROUND_M:
			out.append([at + d, "corner_%+03dm" % int(d), "saddle", -0.06])
	if c.name.contains("steep") or c.name.contains("climb"):
		var top := 0
		for i in pts.size():
			if pts[i].y > pts[top].y:
				top = i
		out.append([cum[top] + 2.0, "top_looking_down", "saddle", LOOK_DOWN])
		places.append(cum[top])
	if out.is_empty():
		var t := grid.tile_of(pts[0].x, pts[0].z)
		for i in pts.size():
			var u := grid.tile_of(pts[i].x, pts[i].z)
			if u != t:
				for d in AROUND_M:
					out.append([cum[i] + d, "seam_%d_%d_%+03dm" % [u.x, u.y, int(d)], "saddle", -0.06])
				t = u
	out = out.filter(func(m: Array) -> bool: return m[0] >= 0.0 and m[0] <= cum[-1])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	places = places.filter(func(m: float) -> bool: return m <= cum[-1] - END_CLEAR_M)
	places.sort()
	var middle: float = out[out.size() / 2][0] if not out.is_empty() else cum[-1] * 0.5
	out.append([places[0] if not places.is_empty() else middle, "outside", "outside", 0.0])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


## Marks along a bridge or tunnel ridden from `from_m` to `to_m` (meters along the way): one every ALONG_EVERY_M past
## its start when it is long, so a deck is seen far from its ends.
static func along_marks(from_m: float, to_m: float) -> Array:
	var out: Array = []
	if to_m - from_m < ALONG_MIN_M:
		return out
	var d := ALONG_EVERY_M
	while from_m + d < to_m - END_CLEAR_M:
		out.append([from_m + d, "along_%dm" % int(d), "saddle", -0.06])
		d += ALONG_EVERY_M
	return out


## The case's bridge or tunnel road this point of the way lies on, or "".
static func _structure_under(p: Vector3, ids: Array, roads: Dictionary) -> String:
	for id in ids:
		var r: Dictionary = roads.get(str(id), {})
		if not r.is_empty() and Route.level_of(r) != "ground":
			var proj := RoadSurface.project(r, Vector2(p.x, p.z))
			if proj.dist < ON_ROAD_M and absf(proj.y - p.y) < ON_ROAD_M:
				return str(id)
	return ""


## [meters, "over" or "under", road id] where the way crosses a bridge or tunnel not its own, more
## than CROSS_DY_M above or below.
static func _crossings(pts: PackedVector3Array, cum: PackedFloat32Array, ids: Array, roads: Dictionary) -> Array:
	var box := Rect2(Vector2(pts[0].x, pts[0].z), Vector2.ZERO)
	for p in pts:
		box = box.expand(Vector2(p.x, p.z))
	var out: Array = []
	for id in roads:
		var r: Dictionary = roads[id]
		if Route.level_of(r) == "ground" or ids.has(id):
			continue
		var rp: Array = r.points
		for j in rp.size() - 1:
			var a := Vector2(rp[j][0], rp[j][2])
			var b := Vector2(rp[j + 1][0], rp[j + 1][2])
			if not box.grow(5.0).has_point(a) and not box.grow(5.0).has_point(b):
				continue
			for i in pts.size() - 1:
				var q: Variant = Geometry2D.segment_intersects_segment(Vector2(pts[i].x, pts[i].z), Vector2(pts[i + 1].x, pts[i + 1].z), a, b)
				if q != null:
					var y := lerpf(float(rp[j][1]), float(rp[j + 1][1]), (q as Vector2).distance_to(a) / maxf(a.distance_to(b), 0.001))
					var dy := y - pts[i].y
					if absf(dy) > CROSS_DY_M:
						out.append([cum[i] + (q as Vector2).distance_to(Vector2(pts[i].x, pts[i].z)), "under" if dy > 0.0 else "over", id])
	return out


static func _nearest(pts: PackedVector3Array, cum: PackedFloat32Array, p: Vector2) -> float:
	var best := 0
	for i in pts.size():
		if Vector2(pts[i].x, pts[i].z).distance_to(p) < Vector2(pts[best].x, pts[best].z).distance_to(p):
			best = i
	return cum[best]
