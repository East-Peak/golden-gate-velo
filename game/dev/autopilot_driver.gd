class_name AutopilotDriver
extends Node
## Rides the loop through the real input actions (no position writes, no resets), then prints one
## summary line and quits with a nonzero exit code if the ride fails. `--trace` also prints a line
## every few simulated seconds (progress, speed, grade, offset), for diagnosing a failed ride.
## `--keys` steers with full key presses only, the way a keyboard player does.

const TIMEOUT_S := 1500.0
const STALL_S := 10.0
const TRACE_EVERY_S := 5.0
const CLIMB_GRADE := 0.04
const CLIMB_SKIP_S := 4.0  # ignore the standing start when judging the slowest climb speed

var _ride: Node
var _stats := RideStats.new()
var _respawns := 0
var _stalled := 0.0
var _elapsed := 0.0
var _trace := false
var _trace_every := TRACE_EVERY_S
var _next_trace := 0.0
var _progress := -1.0
var _worst_excess := -INF
var _worst_at := 0.0
var _keys := false  # --keys: steer like a keyboard player (bang-bang presses) instead of a stick
var _held_key := 0.0


func configured(ride: Node) -> AutopilotDriver:
	_ride = ride
	_trace = _ride.args.has("trace")
	if _trace and str(_ride.args.trace).is_valid_float():
		_trace_every = float(_ride.args.trace)
	_keys = _ride.args.has("keys")
	_ride.bike.steer_device = BikeInput.Device.KEYS if _keys else BikeInput.Device.STICK
	_ride.bike.respawned.connect(func() -> void: _respawns += 1)
	return self


func _physics_process(dt: float) -> void:
	var bike: BikeController = _ride.bike
	var route: Route = _ride.world.route
	var d := Autopilot.decide(bike.state, route, _ride.tuning, _progress, dt)
	_progress = d.progress
	_press("pedal", d.pedal)
	_press("sprint", 1.0 if d.sprint else 0.0)
	_press("brake", d.brake)
	var ask := _steer_ask(d.steer)
	_press("steer_right", maxf(ask, 0.0))
	_press("steer_left", maxf(-ask, 0.0))
	_elapsed += dt
	var hit := route.road_edge_hit(bike.state.x, bike.state.z)
	if hit == null:
		hit = route.nearest_road(bike.state.x, bike.state.z)
	var off := hit.dist if hit != null else INF
	var half := hit.half_width if hit != null else 0.0
	if off - half > _worst_excess:
		_worst_excess = off - half
		_worst_at = route.route_progress(bike.state.x, bike.state.z)
	_stats.sample(bike.state.speed, bike.grade, off, half, _elapsed > CLIMB_SKIP_S)
	_stalled = _stalled + dt if bike.state.speed < 0.3 else 0.0
	if _trace and _elapsed >= _next_trace:
		_next_trace += _trace_every
		print("TRACE t=%.1f s=%.0f m pos=(%.0f,%.0f) hdg=%.0f v=%.1f km/h grade=%.1f%% off=%.1f/%.1f m brake=%.1f steer=%.2f" % [
			_elapsed, d.progress, bike.state.x, bike.state.z, rad_to_deg(bike.state.heading), bike.state.speed * 3.6,
			bike.grade * 100.0, off, half, d.brake, d.steer])
	if _ride.lap.laps >= 1 or _elapsed > TIMEOUT_S or _stalled > STALL_S:
		_report(route, bike)


## On keys, full left, full right or nothing; otherwise the stick position that gives this steer.
func _steer_ask(steer: float) -> float:
	if _keys:
		_held_key = Autopilot.as_keys(steer, _held_key)
		return _held_key
	return BikeInput.stick_for(steer, _ride.tuning)


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _report(route: Route, bike: BikeController) -> void:
	var lap: LapTimer = _ride.lap
	var finished: bool = lap.laps >= 1
	var problems := _stats.problems(_respawns, finished)
	var verdict := "LAP COMPLETE" if problems.is_empty() else "FAILED (%s)" % ", ".join(problems)
	print("AUTOPILOT%s %s lap=%.1fs top=%.1f km/h avg=%.1f km/h worst_off=%.1f m (half-width %.1f m, at %.0f m) slowest_climb=%.1f km/h respawns=%d wall=%.1fs" % [
		" (keys)" if _keys else "", verdict, lap.last_lap, _stats.top_speed * 3.6, _stats.average_speed() * 3.6, _stats.worst_off, _stats.worst_half_width, _worst_at,
		_stats.slowest_climb * 3.6, _respawns, Time.get_ticks_msec() / 1000.0])
	if not finished:
		print("AUTOPILOT stopped at s=%.0f m of %.0f m, elapsed %.0f s" % [route.route_progress(bike.state.x, bike.state.z), route.length(), _elapsed])
	get_tree().quit(0 if problems.is_empty() else 1)
