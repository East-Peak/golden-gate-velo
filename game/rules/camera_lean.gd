class_name CameraLean
extends RefCounted
## The chase camera's share of the bike's lean. The camera follows the (already smooth) lean through
## its own first-order lag, rolls with a share of it under a soft cap so the horizon stays readable,
## and slides a little to the outside of the turn so the bike leans into the corner ahead of it. It
## also looks a little into the turn, by an angle that grows with the turn rate (filtered by the caller).


static func follow(current: float, target: float, tau: float, dt: float) -> float:
	return target if tau <= 0.0001 else lerpf(current, target, 1.0 - exp(-dt / tau))


## Camera roll for a (lagged) lean: opposite in sense, linear for small leans, easing into the cap.
static func roll(lean: float, t: Tuning) -> float:
	return roll_of(lean, t.cam_roll_fraction, t.cam_roll_max_deg)


## The same rule for any share of the lean and any cap in degrees (the bars view takes more of the lean).
static func roll_of(lean: float, fraction: float, cap_deg: float) -> float:
	var cap := deg_to_rad(cap_deg)
	if cap <= 0.0:
		return 0.0
	return -cap * tanh(lean * fraction / cap)


## Where a point height meters up a bike leaned by lean sits: x meters toward the lean, y meters lower
## than if it were upright. A camera fixed to the bike goes with it.
static func over_stem(lean: float, height: float) -> Vector2:
	return Vector2(height * sin(lean), height * (1.0 - cos(lean)))


## Sideways offset in meters along the camera's right: leaning right moves the camera left.
static func lateral(lean: float, t: Tuning) -> float:
	return -t.cam_lateral_shift_m * clampf(lean / deg_to_rad(t.max_lean_deg), -1.0, 1.0)


## How far (radians) the camera aims into the turn for a turn rate: seconds of turn, capped.
static func look_ahead(yaw_rate: float, t: Tuning) -> float:
	var cap := deg_to_rad(t.cam_look_ahead_max_deg)
	return clampf(yaw_rate * t.cam_look_ahead_s, -cap, cap)
