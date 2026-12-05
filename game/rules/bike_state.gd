class_name BikeState
extends RefCounted
## Everything the bike model remembers between steps. Angles in radians, speed in m/s, position
## on the ground plane (x east, z south). Heading is 0 = north (-z) and grows clockwise.
## Lean is positive to the right; steer is the smoothed bar position, -1 left to +1 right.

var x: float = 0.0
var z: float = 0.0
var heading: float = 0.0
var speed: float = 0.0
var lean: float = 0.0
var steer: float = 0.0
var yaw_rate: float = 0.0
var crank: float = 0.0
var wheel: float = 0.0
var cadence_rpm: float = 0.0


static func at(x_: float, z_: float, heading_: float, speed_: float = 0.0) -> BikeState:
	var s := BikeState.new()
	s.x = x_
	s.z = z_
	s.heading = heading_
	s.speed = speed_
	return s


func duplicate() -> BikeState:
	var s := BikeState.new()
	s.x = x
	s.z = z
	s.heading = heading
	s.speed = speed
	s.lean = lean
	s.steer = steer
	s.yaw_rate = yaw_rate
	s.crank = crank
	s.wheel = wheel
	s.cadence_rpm = cadence_rpm
	return s


func forward() -> Vector2:
	return Vector2(sin(heading), -cos(heading))


func to_dict() -> Dictionary:
	return {
		"x": x, "z": z, "heading": heading, "speed": speed, "lean": lean, "steer": steer,
		"yaw_rate": yaw_rate, "crank": crank, "wheel": wheel, "cadence_rpm": cadence_rpm,
	}
