class_name AutopilotDriver
extends Node
## Rides the route through the real input actions (no position writes, no resets), then prints
## what happened: lap time, speeds, and the worst distance from the road centerline.

const TIMEOUT_S := 900.0

var _ride: Node
var _max_off := 0.0
var _top_speed := 0.0
var _top_descent := 0.0
var _stalled := 0.0
var _elapsed := 0.0


func configured(ride: Node) -> AutopilotDriver:
	_ride = ride
	return self


func _physics_process(dt: float) -> void:
	var bike: BikeController = _ride.bike
	var route: Route = _ride.world.route
	var d := Autopilot.decide(bike.state, route, _ride.tuning)
	_press("pedal", d.pedal)
	_press("brake", d.brake)
	_press("steer_right", maxf(d.steer, 0.0))
	_press("steer_left", maxf(-d.steer, 0.0))
	_elapsed += dt
	_top_speed = maxf(_top_speed, bike.state.speed)
	if bike.grade < -0.05:
		_top_descent = maxf(_top_descent, bike.state.speed)
	var hit := route.nearest_road(bike.state.x, bike.state.z)
	if hit != null:
		_max_off = maxf(_max_off, hit.dist)
	_stalled = _stalled + dt if bike.state.speed < 0.3 else 0.0
	if _ride.lap.laps >= 1 or _elapsed > TIMEOUT_S or _stalled > 10.0:
		_report()


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _report() -> void:
	var lap: LapTimer = _ride.lap
	var verdict := "LAP COMPLETE" if lap.laps >= 1 else "DID NOT FINISH"
	print("AUTOPILOT %s lap=%.1fs top=%.1f km/h descent_top=%.1f km/h worst_off_centerline=%.1f m elapsed=%.1fs" % [
		verdict, lap.last_lap, _top_speed * 3.6, _top_descent * 3.6, _max_off, _elapsed])
	get_tree().quit(0 if lap.laps >= 1 else 1)
