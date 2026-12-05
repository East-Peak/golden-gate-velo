class_name RoadMask
extends RefCounted
## Roads baked into a raster so the terrain shader can paint asphalt: nothing is drawn above the
## ground, so nothing can z-fight. Each pixel keeps the signed distance (meters) from the nearest
## road's edge (negative = on the road), the distance to its centerline, and its class.
## to_image() packs this as R = edge distance mapped from [-RANGE, +RANGE] to 0..1, G = class
## (0 none, 0.5 path, 1 road). Only roads within RANGE of a pixel are considered.

enum { NONE, PATH, ROAD }

const RANGE_M := 6.0
const PATH_KINDS := ["footway", "path", "cycleway", "track"]

var origin: Vector2
var pixel: float
var width: int
var height: int
var _edge := PackedFloat32Array()
var _center := PackedFloat32Array()
var _class := PackedByteArray()


static func bake(roads: Array, bounds: Rect2, pixel_m: float) -> RoadMask:
	var m := RoadMask.new()
	m.origin = bounds.position
	m.pixel = pixel_m
	m.width = int(ceil(bounds.size.x / pixel_m)) + 1
	m.height = int(ceil(bounds.size.y / pixel_m)) + 1
	m._edge.resize(m.width * m.height)
	m._edge.fill(RANGE_M)
	m._center.resize(m.width * m.height)
	m._center.fill(RANGE_M * 2.0)
	m._class.resize(m.width * m.height)
	for road in roads:
		var cls := PATH if PATH_KINDS.has(road.kind) else ROAD
		var half := float(road.width_m) * 0.5
		var pts: Array = road.points
		for i in pts.size() - 1:
			m._stamp(Vector2(pts[i][0], pts[i][2]), Vector2(pts[i + 1][0], pts[i + 1][2]), half, cls)
	return m


func edge_distance_at(x: float, z: float) -> float:
	return _edge[_index(x, z)]


func center_distance_at(x: float, z: float) -> float:
	return _center[_index(x, z)]


func class_at(x: float, z: float) -> int:
	return _class[_index(x, z)]


func to_image() -> Image:
	var data := PackedByteArray()
	data.resize(width * height * 2)
	for k in width * height:
		data[k * 2] = clampi(roundi((_edge[k] / RANGE_M * 0.5 + 0.5) * 255.0), 0, 255)
		data[k * 2 + 1] = 0 if _class[k] == NONE else (128 if _class[k] == PATH else 255)
	return Image.create_from_data(width, height, false, Image.FORMAT_RG8, data)


func _index(x: float, z: float) -> int:
	var col := clampi(roundi((x - origin.x) / pixel), 0, width - 1)
	var row := clampi(roundi((z - origin.y) / pixel), 0, height - 1)
	return row * width + col


func _stamp(a: Vector2, b: Vector2, half: float, cls: int) -> void:
	var reach := half + RANGE_M
	var c0 := maxi(0, floori((minf(a.x, b.x) - reach - origin.x) / pixel))
	var c1 := mini(width - 1, ceili((maxf(a.x, b.x) + reach - origin.x) / pixel))
	var r0 := maxi(0, floori((minf(a.y, b.y) - reach - origin.y) / pixel))
	var r1 := mini(height - 1, ceili((maxf(a.y, b.y) + reach - origin.y) / pixel))
	var ab := b - a
	var len_sq := maxf(ab.length_squared(), 0.0001)
	for r in range(r0, r1 + 1):
		var pz := origin.y + r * pixel
		for c in range(c0, c1 + 1):
			var p := Vector2(origin.x + c * pixel, pz)
			var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			var edge := d - half
			var k := r * width + c
			if edge < _edge[k]:
				_edge[k] = edge
				_class[k] = cls
			if d < _center[k]:
				_center[k] = d
