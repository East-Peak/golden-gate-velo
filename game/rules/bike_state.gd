class_name BikeState
extends RefCounted
## Everything the bike model remembers between steps. Angles in radians, speed in m/s, position
## on the ground plane (x east, z south). Heading is 0 = north (-z) and grows clockwise.
## Lean is positive to the right; steer is the smoothed bar position, -1 left to +1 right.
## Speed is negative only when the rider walks the bike backward or it rolls back with feet down.

var x: float = 0.0
var z: float = 0.0
var heading: float = 0.0
var speed: float = 0.0
var lean: float = 0.0
var lean_vel: float = 0.0  # rad/s: the lean spring's velocity
var steer: float = 0.0
var steer_in: float = 0.0  # the first stage of the key smoothing
var yaw_rate: float = 0.0
var crank: float = 0.0
var wheel: float = 0.0
var cadence_rpm: float = 0.0
var feet_down: bool = false  # stopped, walking back or rolling back: for the picture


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
	s.lean_vel = lean_vel
	s.steer = steer
	s.steer_in = steer_in
	s.yaw_rate = yaw_rate
	s.crank = crank
	s.wheel = wheel
	s.cadence_rpm = cadence_rpm
	s.feet_down = feet_down
	return s


## The state part way (fraction f) from tick a to tick b, for the picture between physics ticks.
## Continuous values blend; heading takes the short way round; counters and flags come from b.
static func blend(a: BikeState, b: BikeState, f: float) -> BikeState:
	if f <= 0.0:
		return a.duplicate()
	var s := b.duplicate()
	s.x = lerpf(a.x, b.x, f)
	s.z = lerpf(a.z, b.z, f)
	s.heading = b.heading if f >= 1.0 else wrapf(lerp_angle(a.heading, b.heading, f), -PI, PI)
	s.speed = lerpf(a.speed, b.speed, f)
	s.lean = lerpf(a.lean, b.lean, f)
	s.lean_vel = lerpf(a.lean_vel, b.lean_vel, f)
	s.steer = lerpf(a.steer, b.steer, f)
	s.steer_in = lerpf(a.steer_in, b.steer_in, f)
	s.yaw_rate = lerpf(a.yaw_rate, b.yaw_rate, f)
	return s


func forward() -> Vector2:
	return Vector2(sin(heading), -cos(heading))


func to_dict() -> Dictionary:
	return {
		"x": x, "z": z, "heading": heading, "speed": speed, "lean": lean, "lean_vel": lean_vel,
		"steer": steer, "steer_in": steer_in, "yaw_rate": yaw_rate, "crank": crank, "wheel": wheel,
		"cadence_rpm": cadence_rpm, "feet_down": feet_down,
	}
