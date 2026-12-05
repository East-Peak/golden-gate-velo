class_name GroundMask
extends RefCounted
## The area polygons rasterized one pixel per height-grid node, one channel per ground type, for
## the terrain shader: R wood, G sand, B parking, A lawn (a small mapped grass area: a field, a
## green, a lawn). Water is not a channel: the DEM already sinks it. Kinds are painted in a fixed
## priority (lawn, then wood, sand, parking on top) whatever order the file lists them, and a huge
## "grass" polygon is the surrounding park, not a lawn, so it is skipped.

const CHANNEL := {"grass": 3, "wood": 0, "sand": 1, "parking": 2}
const PAINT_ORDER := ["grass", "wood", "sand", "parking"]
const MAX_LAWN_M2 := 600000.0

var _origin: Vector2
var _step: float
var width: int
var height: int
var _px := PackedByteArray()


func _init(origin: Vector2, step: float, cols: int, rows: int, areas: Array) -> void:
	_origin = origin
	_step = step
	width = cols
	height = rows
	_px.resize(cols * rows * 4)
	for kind in PAINT_ORDER:
		for area in areas:
			if area.kind == kind and (kind != "grass" or _area(area.polygon) <= MAX_LAWN_M2):
				_fill(area.polygon, CHANNEL[kind])


## Channel value (0 or 255) at the pixel nearest (x, z); channel 0..3 as in the class doc.
func value_at(x: float, z: float, channel: int) -> int:
	var col := clampi(roundi((x - _origin.x) / _step), 0, width - 1)
	var row := clampi(roundi((z - _origin.y) / _step), 0, height - 1)
	return _px[(row * width + col) * 4 + channel]


func to_image() -> Image:
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, _px)


func _fill(polygon: Array, channel: int) -> void:
	var min_z := INF
	var max_z := -INF
	for p in polygon:
		min_z = minf(min_z, p[1])
		max_z = maxf(max_z, p[1])
	var row0 := maxi(0, ceili((min_z - _origin.y) / _step))
	var row1 := mini(height - 1, floori((max_z - _origin.y) / _step))
	for row in range(row0, row1 + 1):
		var z := _origin.y + row * _step
		var xs: Array[float] = []
		for i in polygon.size():
			var a: Array = polygon[i]
			var b: Array = polygon[(i + 1) % polygon.size()]
			if (a[1] <= z) != (b[1] <= z):
				xs.append(a[0] + (z - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var col0 := maxi(0, ceili((xs[k] - _origin.x) / _step))
			var col1 := mini(width - 1, floori((xs[k + 1] - _origin.x) / _step))
			for col in range(col0, col1 + 1):
				var base := (row * width + col) * 4
				_px[base] = 0
				_px[base + 1] = 0
				_px[base + 2] = 0
				_px[base + 3] = 0
				_px[base + channel] = 255


static func _area(polygon: Array) -> float:
	var s := 0.0
	for i in polygon.size():
		var a: Array = polygon[i]
		var b: Array = polygon[(i + 1) % polygon.size()]
		s += a[0] * b[1] - b[0] * a[1]
	return absf(s) * 0.5
