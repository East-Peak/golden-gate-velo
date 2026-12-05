class_name GeoLocal
extends RefCounted
## Latitude/longitude to the data's local plane (x east, z south, meters, origin at the box
## center): the spherical azimuthal equidistant projection the ingest uses.

const EARTH_RADIUS_M := 6371008.8

var _lat0: float
var _lon0: float


func _init(lat0: float, lon0: float) -> void:
	_lat0 = deg_to_rad(lat0)
	_lon0 = deg_to_rad(lon0)


## Returns Vector2(x east, z south).
func to_local(lat: float, lon: float) -> Vector2:
	var phi := deg_to_rad(lat)
	var dlon := deg_to_rad(lon) - _lon0
	var cos_c := sin(_lat0) * sin(phi) + cos(_lat0) * cos(phi) * cos(dlon)
	var c := acos(clampf(cos_c, -1.0, 1.0))
	if c < 1e-12:
		return Vector2.ZERO
	var k := EARTH_RADIUS_M * c / sin(c)
	var east := k * cos(phi) * sin(dlon)
	var north := k * (cos(_lat0) * sin(phi) - sin(_lat0) * cos(phi) * cos(dlon))
	return Vector2(east, -north)
