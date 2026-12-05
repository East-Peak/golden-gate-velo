class_name FootprintMask
extends RefCounted
## Building footprints (plus a margin) rasterized on a coarse grid: "is a building here?" for
## keeping trees out of walls. polygons: Array of Array of [x, z].

var _origin: Vector2
var _step: float
var _cols: int
var _rows: int
var _cells := PackedByteArray()


func _init(bounds: Rect2, step: float, polygons: Array, margin_m: float) -> void:
	_origin = bounds.position
	_step = step
	_cols = int(ceil(bounds.size.x / step)) + 1
	_rows = int(ceil(bounds.size.y / step)) + 1
	_cells.resize(_cols * _rows)
	var reach := int(ceil(margin_m / step))
	for poly in polygons:
		_fill(poly, reach)


func covers(x: float, z: float) -> bool:
	var col := roundi((x - _origin.x) / _step)
	var row := roundi((z - _origin.y) / _step)
	if col < 0 or row < 0 or col >= _cols or row >= _rows:
		return false
	return _cells[row * _cols + col] != 0


func _fill(poly: Array, reach: int) -> void:
	var min_z := INF
	var max_z := -INF
	for p in poly:
		min_z = minf(min_z, p[1])
		max_z = maxf(max_z, p[1])
	var row0 := maxi(0, floori((min_z - _origin.y) / _step) - reach)
	var row1 := mini(_rows - 1, ceili((max_z - _origin.y) / _step) + reach)
	for row in range(row0, row1 + 1):
		var z := clampf(_origin.y + row * _step, min_z + 0.001, max_z - 0.001)  # margin rows reuse the end rows
		var xs: Array[float] = []
		for i in poly.size():
			var a: Array = poly[i]
			var b: Array = poly[(i + 1) % poly.size()]
			if (a[1] <= z) != (b[1] <= z):
				xs.append(a[0] + (z - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var c0 := maxi(0, floori((xs[k] - _origin.x) / _step) - reach)
			var c1 := mini(_cols - 1, ceili((xs[k + 1] - _origin.x) / _step) + reach)
			for col in range(c0, c1 + 1):
				_cells[row * _cols + col] = 1
