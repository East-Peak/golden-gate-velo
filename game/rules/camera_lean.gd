class_name CameraLean
extends RefCounted
## The chase camera's share of the bike's lean. The camera follows the (already smooth) lean through
## its own first-order lag, rolls with a share of it under a soft cap so the horizon stays readable,
## and slides a little to the outside of the turn so the bike leans into the corner ahead of it.


static func follow(current: float, target: float, tau: float, dt: float) -> float:
	return target if tau <= 0.0001 else lerpf(current, target, 1.0 - exp(-dt / tau))


## Camera roll for a (lagged) lean: opposite in sense, linear for small leans, easing into the cap.
static func roll(lean: float, t: Tuning) -> float:
	var cap := deg_to_rad(t.cam_roll_max_deg)
	if cap <= 0.0:
		return 0.0
	return -cap * tanh(lean * t.cam_roll_fraction / cap)


## Sideways offset in meters along the camera's right: leaning right moves the camera left.
static func lateral(lean: float, t: Tuning) -> float:
	return -t.cam_lateral_shift_m * clampf(lean / deg_to_rad(t.max_lean_deg), -1.0, 1.0)
