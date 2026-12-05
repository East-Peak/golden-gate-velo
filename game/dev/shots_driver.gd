class_name ShotsDriver
extends Node
## Scripted screenshots for review: drops the bike at a place, drives it through the real input
## actions for a few seconds, saves the viewport, and moves on. Quits when done.

const SCENES := [
	# name, drop key index (-1 = start), seconds before the shot, input phases [{t, pedal, sprint, brake, steer}]
	{"name": "standing", "drop": -1, "wait": 0.6, "inputs": {}},
	{"name": "cruising", "drop": 0, "wait": 5.0, "inputs": {"pedal": 1.0}},
	{"name": "cornering", "drop": 3, "wait": 7.0, "inputs": {"pedal": 1.0}, "autopilot": true},
	{"name": "climbing", "drop": 1, "wait": 5.0, "inputs": {"pedal": 1.0}},
	{"name": "descending", "drop": 2, "wait": 7.0, "inputs": {"autopilot_steer": true}, "autopilot": true},
	{"name": "sprint", "drop": 0, "wait": 4.0, "inputs": {"pedal": 1.0, "sprint": 1.0}},
	{"name": "panel", "drop": 0, "wait": 3.0, "inputs": {"pedal": 1.0}, "panel": true},
]

## Rider review: each pose seen side-on and three-quarter from behind. {pose, crank, lean}
const RIDER_POSES := [
	{"pose": "hoods_cruise", "crank": 0.0, "lean": 0.0},
	{"pose": "hoods_cruise", "crank": 2.2, "lean": 0.0},
	{"pose": "drops", "crank": 0.0, "lean": 0.0},
	{"pose": "climb_seated_tops", "crank": 0.0, "lean": 0.0},
	{"pose": "aero_tuck", "crank": 1.5 * PI, "lean": 0.0},
	{"pose": "coast_corner", "crank": PI, "lean": 0.5},
]
const RIDER_VIEWS := ["side", "rear34"]

var _ride: Node
var _dir: String
var _index := -1
var _timer := 0.0
var _phase := "start"
var _scene: Dictionary


func configured(ride: Node, dir: String) -> ShotsDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	if ride.args.has("riders"):
		_phase = "riders"
		run_riders.call_deferred()
	return self


func _physics_process(dt: float) -> void:
	if _phase == "riders":
		return
	if _phase == "start":
		_next_scene()
		return
	_timer += dt
	var bike: BikeController = _ride.bike
	if _scene.get("autopilot", false):
		var d := Autopilot.decide(bike.state, _ride.world.route, _ride.tuning)
		_press("steer_right", maxf(d.steer, 0.0))
		_press("steer_left", maxf(-d.steer, 0.0))
		_press("brake", d.brake)
		_press("pedal", d.pedal)
	if _timer >= _scene.wait and _phase == "run":
		_phase = "shoot"
		RenderingServer.frame_post_draw.connect(_save, CONNECT_ONE_SHOT)


func _next_scene() -> void:
	_release_all()
	_index += 1
	if _index >= SCENES.size():
		print("SHOTS saved to ", _dir)
		get_tree().quit()
		return
	_scene = SCENES[_index]
	_timer = 0.0
	_phase = "run"
	var bike: BikeController = _ride.bike
	if _scene.drop >= 0:
		bike.teleport_to_drop(_scene.drop)
	else:
		_ride._start_on_route(_ride.world.route.length())
	bike.rider.reserve_j = bike.rider.capacity_j()
	for action in _scene.inputs:
		if _scene.inputs[action] is float:
			Input.action_press(action, _scene.inputs[action])
	if _scene.get("panel", false):
		_ride.panel.visible = true


func _save() -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%02d_%s.png" % [_dir, _index, _scene.name])
	_ride.panel.visible = false
	_phase = "start"


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _release_all() -> void:
	TuningPanel.release_riding_inputs()


## Rider review mode (--shots with --riders): fixed cameras, forced poses, bike held still.
func run_riders() -> void:
	var bike: BikeController = _ride.bike
	bike.enabled = false
	bike.teleport_to_drop(0)
	_ride.hud.visible = false
	var cam: ChaseCamera = _ride.camera
	for entry in RIDER_POSES:
		bike.visual.debug = entry
		bike.state.lean = entry.lean
		bike.state.steer = 0.0
		for view in RIDER_VIEWS:
			bike.visual.pose(bike.state, false, false, 0.0, 0.0)
			bike.state.lean = entry.lean
			bike.visual.rotation.z = -entry.lean
			cam.fixed_view = _view(bike, view)
			await get_tree().create_timer(0.3).timeout
			await RenderingServer.frame_post_draw
			var name := "rider_%s_%.1f_%s" % [entry.pose, entry.crank, view]
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])
	print("SHOTS saved to ", _dir)
	get_tree().quit()


func _view(bike: BikeController, view: String) -> Transform3D:
	var origin := bike.global_position + Vector3(0, 0.85, 0)
	var right := bike.global_transform.basis.x
	var forward := -bike.global_transform.basis.z
	var eye: Vector3
	if view == "side":
		eye = origin + right * 2.6
	else:
		eye = origin - forward * 2.2 + right * 1.5 + Vector3(0, 0.45, 0)
	return Transform3D(Basis.looking_at(origin - eye, Vector3.UP), eye)
