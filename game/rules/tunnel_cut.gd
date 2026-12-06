class_name TunnelCut
extends RefCounted
## Where the ground is not drawn because a tunnel is there: inside a tunnel road's corridor (its
## width), wherever the ground lies below the tunnel floor plus its clear height. That opens the
## mouth where the road goes into the hill and leaves the hill (and the streets on it) over the bore.

var _index := SegmentIndex.new()
var _half := {}  # owner -> half width
var _ends := {}  # owner -> [first point, direction into the tunnel, last point, direction out]
var _clear: float


func _init(roads: Array, clear_height_m: float) -> void:
	_clear = clear_height_m
	for i in roads.size():
		var r: Dictionary = roads[i]
		if Route.level_of(r) != "tunnel":
			continue
		var pts := PackedVector2Array()
		var ys := PackedFloat32Array()
		for p in r.points:
			pts.append(Vector2(p[0], p[2]))
			ys.append(p[1])
		_index.add_polyline(i, pts, ys)
		_half[i] = float(r.width_m) * 0.5
		var last := pts.size() - 1
		_ends[i] = [pts[0], (pts[1] - pts[0]).normalized(), pts[last], (pts[last] - pts[last - 1]).normalized()]


func is_empty() -> bool:
	return _half.is_empty()


func hides(x: float, z: float, ground_y: float) -> bool:
	var p := Vector2(x, z)
	for n in _index.within(p, 30.0):
		if n.dist > _half[n.owner] or _beyond_an_end(n.owner, p):
			continue
		var floor_y := lerpf(_index.seg_ya[n.segment], _index.seg_yb[n.segment], n.t)
		if ground_y < floor_y + _clear:
			return true
	return false


## Past either end of the tunnel along its line: not in the corridor (a road carries on there).
func _beyond_an_end(owner: int, p: Vector2) -> bool:
	var e: Array = _ends[owner]
	return (p - e[0]).dot(e[1]) < 0.0 or (p - e[2]).dot(e[3]) > 0.0
