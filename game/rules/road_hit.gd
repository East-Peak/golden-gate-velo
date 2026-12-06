class_name RoadHit
extends RefCounted
## The nearest point on a road: where it is, how far away, and which way the road runs there
## (radians, 0 = north, clockwise, in the polyline's own direction).

var road_id: String
var x: float
var y: float
var z: float
var dist: float
var heading: float
var half_width: float
var level: String = "ground"  # ground, bridge or tunnel
