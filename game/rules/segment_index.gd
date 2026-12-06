class_name SegmentIndex
extends RefCounted
## A spatial hash of line segments for nearest-point queries on the ground plane. An owner's
## segments can be removed again; their slots are reused, so memory follows what is live.

const CELL := 16.0
const MAX_SEARCH_M := 20000.0

var seg_a := PackedVector2Array()
var seg_b := PackedVector2Array()
var seg_owner := PackedInt32Array()
var seg_ya := PackedFloat32Array()  # optional heights at each segment's ends
var seg_yb := PackedFloat32Array()
var _cells := {}
var _owned := {}  # owner -> PackedInt32Array of its segments
var _free := PackedInt32Array()


func add_polyline(owner: int, points: PackedVector2Array, heights: PackedFloat32Array = PackedFloat32Array()) -> void:
	for i in points.size() - 1:
		var ya := heights[i] if not heights.is_empty() else 0.0
		var yb := heights[i + 1] if not heights.is_empty() else 0.0
		_add_segment(owner, points[i], points[i + 1], ya, yb)


func remove_owner(owner: int) -> void:
	for s in _owned.get(owner, PackedInt32Array()):
		_each_cell(seg_a[s], seg_b[s], func(key: int) -> void:
			var list: PackedInt32Array = _cells[key]
			list.remove_at(list.find(s))
			if list.is_empty():
				_cells.erase(key)
			else:
				_cells[key] = list)
		seg_owner[s] = -1
		_free.append(s)
	_owned.erase(owner)


## {segment, owner, t, point, dist} for the nearest segment within max_dist, or {} if none.
func nearest(p: Vector2, max_dist: float = INF) -> Dictionary:
	var limit := minf(max_dist, MAX_SEARCH_M)
	var cx := floori(p.x / CELL)
	var cy := floori(p.y / CELL)
	var best := {}
	var best_d := INF
	var r := 0
	while float(r - 1) * CELL <= minf(best_d, limit):
		for key in _ring_keys(cx, cy, r):
			var segs: PackedInt32Array = _cells.get(key, PackedInt32Array())
			for s in segs:
				var hit := _project(p, s)
				if hit.dist < best_d:
					best_d = hit.dist
					best = hit
		r += 1
	return best if best_d <= max_dist else {}


## Every segment within radius of p, as the same dictionaries nearest() returns (unordered).
func within(p: Vector2, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen := {}
	var cx := floori(p.x / CELL)
	var cy := floori(p.y / CELL)
	var rings := ceili(radius / CELL) + 1
	for r in rings + 1:
		for key in _ring_keys(cx, cy, r):
			for s in _cells.get(key, PackedInt32Array()):
				if seen.has(s):
					continue
				seen[s] = true
				var hit := _project(p, s)
				if hit.dist <= radius:
					out.append(hit)
	return out


func _project(p: Vector2, s: int) -> Dictionary:
	var ab := seg_b[s] - seg_a[s]
	var t := clampf((p - seg_a[s]).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var point := seg_a[s] + ab * t
	return {"segment": s, "owner": seg_owner[s], "t": t, "point": point, "dist": p.distance_to(point)}


func _add_segment(owner: int, a: Vector2, b: Vector2, ya: float, yb: float) -> void:
	var index := seg_a.size()
	if _free.is_empty():
		seg_a.append(a)
		seg_b.append(b)
		seg_owner.append(owner)
		seg_ya.append(ya)
		seg_yb.append(yb)
	else:
		index = _free[_free.size() - 1]
		_free.remove_at(_free.size() - 1)
		seg_a[index] = a
		seg_b[index] = b
		seg_owner[index] = owner
		seg_ya[index] = ya
		seg_yb[index] = yb
	if not _owned.has(owner):
		_owned[owner] = PackedInt32Array()
	_owned[owner].append(index)
	_each_cell(a, b, func(key: int) -> void:
		if not _cells.has(key):
			_cells[key] = PackedInt32Array()
		_cells[key].append(index))


func _each_cell(a: Vector2, b: Vector2, visit: Callable) -> void:
	for cy in range(floori(minf(a.y, b.y) / CELL), floori(maxf(a.y, b.y) / CELL) + 1):
		for cx in range(floori(minf(a.x, b.x) / CELL), floori(maxf(a.x, b.x) / CELL) + 1):
			visit.call(_key(cx, cy))


static func _key(cx: int, cy: int) -> int:
	return (cy + 32768) * 65536 + (cx + 32768)


static func _ring_keys(cx: int, cy: int, r: int) -> PackedInt64Array:
	var keys := PackedInt64Array()
	if r == 0:
		keys.append(_key(cx, cy))
		return keys
	for i in range(-r, r + 1):
		keys.append(_key(cx + i, cy - r))
		keys.append(_key(cx + i, cy + r))
	for i in range(-r + 1, r):
		keys.append(_key(cx - r, cy + i))
		keys.append(_key(cx + r, cy + i))
	return keys
