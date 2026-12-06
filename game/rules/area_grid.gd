class_name AreaGrid
extends RefCounted
## Area polygons (wood, sand, water, parking...) rasterized once onto a grid, so asking what is
## under a point is an array lookup. Later polygons overwrite earlier ones; anything uncovered is grass.
## An area's "holes" (a clearing in a wood, an island in a pond) are not part of it.

var _origin: Vector2
var _cell: float
var _cols: int
var _rows: int
var _kinds := PackedByteArray()


func _init(bounds: Rect2, cell: float, areas: Array) -> void:
	_origin = bounds.position
	_cell = cell
	_cols = int(ceil(bounds.size.x / cell)) + 1
	_rows = int(ceil(bounds.size.y / cell)) + 1
	_kinds.resize(_cols * _rows)
	_kinds.fill(Surface.Kind.GRASS)
	for area in areas:
		var rings: Array = [area.polygon]
		rings.append_array(area.get("holes", []))
		_fill(rings, Surface.from_area_kind(area.kind))


func kind_at(x: float, z: float) -> Surface.Kind:
	var col := roundi((x - _origin.x) / _cell)
	var row := roundi((z - _origin.y) / _cell)
	if col < 0 or row < 0 or col >= _cols or row >= _rows:
		return Surface.Kind.GRASS
	return _kinds[row * _cols + col] as Surface.Kind


## Scanline fill, even-odd over all rings, so holes stay unfilled.
func _fill(rings: Array, kind: Surface.Kind) -> void:
	var min_z := INF
	var max_z := -INF
	for p in rings[0]:
		min_z = minf(min_z, p[1])
		max_z = maxf(max_z, p[1])
	var row0 := maxi(0, ceili((min_z - _origin.y) / _cell))
	var row1 := mini(_rows - 1, floori((max_z - _origin.y) / _cell))
	for row in range(row0, row1 + 1):
		var z := _origin.y + row * _cell
		var xs: Array[float] = []
		for polygon: Array in rings:
			for i in polygon.size():
				var a: Array = polygon[i]
				var b: Array = polygon[(i + 1) % polygon.size()]
				if (a[1] <= z) != (b[1] <= z):
					xs.append(a[0] + (z - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var col0 := maxi(0, ceili((xs[k] - _origin.x) / _cell))
			var col1 := mini(_cols - 1, floori((xs[k + 1] - _origin.x) / _cell))
			for col in range(col0, col1 + 1):
				_kinds[row * _cols + col] = kind
