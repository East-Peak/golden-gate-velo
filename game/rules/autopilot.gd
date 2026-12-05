class_name Autopilot
extends RefCounted
## Decides what a rider would press to follow the route: pure pursuit for steering (with the
## feed-forward lean the model needs), and braking so the speed fits the tightest bend ahead.
## It only returns the same asks a player makes; the caller feeds them through the input actions.

const GRAVITY := 9.81
const LOOK_BASE_M := 5.0
const LOOK_PER_MS := 0.7
const COMFORT_LATERAL := 5.0  # m/s^2 it is happy to corner at
const BRAKE_FRACTION := 0.8  # share of the bike's braking it plans on
const SCAN_STEP_M := 6.0
const SCAN_AHEAD_M := 90.0
const CURVATURE_SPAN_M := 6.0
const PROPORTIONAL_GAIN := 0.6


## {pedal, sprint, brake, steer}
static func decide(s: BikeState, route: Route, t: Tuning) -> Dictionary:
	var progress := route.route_progress(s.x, s.z)
	return {"pedal": 1.0, "sprint": false, "brake": _brake(s, route, t, progress), "steer": _steer(s, route, t, progress)}


static func _steer(s: BikeState, route: Route, t: Tuning, progress: float) -> float:
	var look := LOOK_BASE_M + LOOK_PER_MS * s.speed
	var target := route.point_at(progress + look)
	var to := Vector2(target.x - s.x, target.z - s.z)
	var err := wrapf(atan2(to.x, -to.y) - s.heading, -PI, PI)
	var curvature := 2.0 * sin(err) / maxf(to.length(), 1.0)
	var lean_steer := atan(s.speed * s.speed * curvature / GRAVITY) / (BikeModel.authority(s.speed, t) * deg_to_rad(t.max_lean_deg))
	var bar_steer := atan(t.wheelbase_m * curvature) / deg_to_rad(t.max_steer_angle_deg)
	var blend := smoothstep(t.low_speed_blend_start_ms, t.low_speed_blend_end_ms, s.speed)
	return clampf(lerpf(bar_steer, lean_steer, blend) + PROPORTIONAL_GAIN * err, -1.0, 1.0)


static func _brake(s: BikeState, route: Route, t: Tuning, progress: float) -> float:
	var decel := t.brake_decel_ms2 * BRAKE_FRACTION
	var d := SCAN_STEP_M
	while d <= SCAN_AHEAD_M:
		var curvature := _curvature(route, progress + d)
		if curvature > 0.0:
			var allowed_sq := COMFORT_LATERAL / curvature
			if s.speed * s.speed > allowed_sq + 2.0 * decel * d:
				return 1.0
		d += SCAN_STEP_M
	return 0.0


static func _curvature(route: Route, dist: float) -> float:
	var h0 := route.heading_at(dist - CURVATURE_SPAN_M)
	var h1 := route.heading_at(dist + CURVATURE_SPAN_M)
	return absf(wrapf(h1 - h0, -PI, PI)) / (2.0 * CURVATURE_SPAN_M)
