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

## Rider review (--riders): the bike held still while the rider is driven through made-up riding
## states long enough for every spring to settle, then shot from fixed views.
## {name, speed, lean, yaw (rad/s), crank, pedal, sprint, grade, views}
const RIDER_SCENES := [
	{"name": "hoods_crank000", "speed": 9.0, "crank": 0.0, "pedal": true, "views": ["side"]},
	{"name": "hoods_crank090", "speed": 9.0, "crank": 0.5 * PI, "pedal": true, "views": ["side"]},
	{"name": "hoods_crank180", "speed": 9.0, "crank": PI, "pedal": true, "views": ["side", "rear34", "chase", "hands", "hands_side", "feet"]},
	{"name": "drops", "speed": 11.0, "crank": 0.5 * PI, "sprint": true, "views": ["side", "chase", "hands", "hands_side"]},
	{"name": "hoods_crank270", "speed": 9.0, "crank": 1.5 * PI, "pedal": true, "views": ["side", "front34", "feet"]},
	{"name": "climb_tops", "speed": 5.0, "crank": 0.3, "pedal": true, "grade": 0.06, "views": ["side", "hands", "hands_side"]},
	{"name": "tuck_descend", "speed": 16.0, "crank": 0.0, "grade": -0.06, "views": ["side", "front34", "hands"]},
	{"name": "drops_corner_exit", "speed": 9.0, "lean": 0.2, "yaw": 0.3, "crank": PI, "views": ["side", "hands", "hands_side"]},
	{"name": "corner_left", "speed": 10.0, "lean": -0.6, "yaw": -0.9, "crank": 0.0, "views": ["rear", "front"]},
	{"name": "corner_right", "speed": 10.0, "lean": 0.6, "yaw": 0.9, "crank": 0.0, "views": ["rear", "front", "side"]},
	{"name": "sprint_rock", "speed": 12.0, "crank": 1.5 * PI, "pedal": true, "sprint": true, "views": ["front", "rear34", "side"]},
	{"name": "stand_climb", "speed": 4.0, "crank": 1.5 * PI, "pedal": true, "grade": 0.1, "views": ["side", "rear", "chase", "rear34"]},
	{"name": "stopped", "speed": 0.0, "crank": 0.0, "views": ["rear34", "side", "front", "feet"]},
	{"name": "walk_back", "speed": -0.8, "crank": 0.0, "views": ["rear34", "side"]},
]
const SETTLE_FRAMES := 180
const FLICK_FRAMES := 40  # consecutive frames shot through a left-right flick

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


## Rider review mode (--shots with --riders): fixed cameras, made-up riding states, bike held still.
func run_riders() -> void:
	var bike: BikeController = _ride.bike
	bike.enabled = false
	bike.teleport_to_drop(0)
	_ride.hud.visible = false
	var cam: ChaseCamera = _ride.camera
	for entry in RIDER_SCENES:
		for i in SETTLE_FRAMES:
			_drive(bike, entry, 1.0 / 60.0)
		for view in entry.views:
			cam.fixed_view = _view(bike, view)
			await _shoot("rider_%s_%s" % [entry.name, view])
	for i in SETTLE_FRAMES + FLICK_FRAMES:
		var lean := 0.55 * clampf(lerpf(-1.0, 1.0, (i - SETTLE_FRAMES - 8) / 14.0), -1.0, 1.0)
		_drive(bike, {"speed": 10.0, "lean": lean, "yaw": lean * 1.5, "crank": 0.0}, 1.0 / 60.0)
		if i < SETTLE_FRAMES:
			continue
		cam.fixed_view = _view(bike, "rear")
		await _shoot("flick_%02d" % (i - SETTLE_FRAMES))
	print("SHOTS saved to ", _dir)
	get_tree().quit()


func _drive(bike: BikeController, entry: Dictionary, dt: float) -> void:
	var s := bike.state
	s.speed = entry.speed
	s.lean = entry.get("lean", 0.0)
	s.yaw_rate = entry.get("yaw", 0.0)
	s.crank = entry.crank
	s.feet_down = entry.speed <= 0.0
	bike.visual.rotation = Vector3(0.0, 0.0, -s.lean)
	bike.visual.pose(s, entry.get("pedal", false), entry.get("sprint", false), entry.get("grade", 0.0), dt)


func _shoot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])


func _view(bike: BikeController, view: String) -> Transform3D:
	var origin := bike.global_position + Vector3(0, 0.85, 0)
	var right := bike.global_transform.basis.x
	var forward := -bike.global_transform.basis.z
	var eye: Vector3
	match view:
		"side":
			eye = origin + right * 2.6
		"rear":
			eye = origin - forward * 3.0 + Vector3(0, 0.3, 0)
		"front":
			eye = origin + forward * 3.0 + Vector3(0, 0.2, 0)
		"front34":
			eye = origin + forward * 2.2 + right * 1.5 + Vector3(0, 0.3, 0)
		"hands":  # close on the cockpit from in front and to the right
			origin = bike.global_position + forward * 0.45 + right * 0.15 + Vector3(0, 0.88, 0)
			eye = origin + forward * 0.35 + right * 0.45 + Vector3(0, 0.15, 0)
		"hands_side":  # the right hand from outside, level with the bar
			origin = bike.global_position + forward * 0.45 + right * 0.2 + Vector3(0, 0.85, 0)
			eye = origin + right * 0.6 + Vector3(0, 0.05, 0)
		"chase":  # where the riding camera sits at rest: behind and above, aimed up the road
			var t: Tuning = _ride.tuning
			eye = bike.global_position - forward * t.cam_distance_m + Vector3(0, t.cam_height_m, 0)
			origin = bike.global_position + forward * ChaseCamera.AIM_DISTANCE_M + Vector3(0, t.cam_look_height_m, 0)
		"feet":  # close on the drivetrain side
			origin = bike.global_position + Vector3(0, 0.3, 0.09)
			eye = origin + right * 0.75 + forward * 0.15 + Vector3(0, 0.1, 0)
		_:
			eye = origin - forward * 2.2 + right * 1.5 + Vector3(0, 0.45, 0)
	return Transform3D(Basis.looking_at(origin - eye, Vector3.UP), eye)
