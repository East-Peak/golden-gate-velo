class_name CameraReviewDriver
extends Node
## Look-around camera review (scripts/shots --camera): rides to a straight and a corner, freezes the
## bike there, and saves labeled pictures of the three views, glances, looking behind, mouse looks,
## the rider's head from outside, and a strip of frames through a release. It also prints measured
## numbers: the time for the view to come back after release, the largest one-frame step of the
## camera through every kind of change (nothing may cut), and a sweep of every view and look
## direction at many places that checks the camera is never under the ground or inside a building.

const SPOTS := [
	{"name": "straight", "drop": 0, "ride_s": 5.0},
	{"name": "corner", "drop": 3, "ride_s": 7.0, "autopilot": true},
]
const VIEW_NAMES := ["chase", "close", "bars"]
const SETTLE_FRAMES := 100
const MOUSE_LOOKS := [[45.0, 0.0], [-90.0, 0.0], [0.0, 30.0], [0.0, -35.0], [150.0, 10.0], [-30.0, -20.0]]
const STRIP_TIMES_S := [0.3, 0.9, 1.2, 1.5, 1.8, 2.2, 2.7, 3.5]
const RETURNED_RAD := 0.034906585  # two degrees
const SWEEP_YAWS_DEG := [-180.0, -135.0, -90.0, -45.0, 0.0, 45.0, 90.0, 135.0, 180.0]
const SWEEP_PITCHES_DEG := [-40.0, 0.0, 35.0]
const SWEEP_SPOTS := [[690.0, 233.0, 1.0], [380.0, -380.0, 0.4], [-950.0, -1200.0, 2.0]]
const SWEEP_DROPS := 5
const SWEEP_ROUTE_M := [3600.0, 5200.0]

var _ride: Node
var _dir: String
var _count := 0
var _riding := false
var _frozen := false
var _autopilot := false
var _cam: ChaseCamera
var _bike: BikeController
var _prev: Transform3D
var _worst_pos := 0.0
var _worst_deg := 0.0
var _tracking := false


func configured(ride: Node, dir: String) -> CameraReviewDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	run.call_deferred()
	return self


func _physics_process(dt: float) -> void:
	if _riding:
		_press("pedal", 1.0)
		if _autopilot:
			var d := Autopilot.decide(_bike.state, _ride.world.route, _ride.tuning)
			_press("steer_right", maxf(d.steer, 0.0))
			_press("steer_left", maxf(-d.steer, 0.0))
			_press("brake", d.brake)
			_press("pedal", d.pedal)
	elif _frozen:
		_bike.visual.pose(_bike.state, true, false, 0.0, dt)


func _process(_dt: float) -> void:
	if not _tracking:
		return
	var now := _cam.global_transform
	_worst_pos = maxf(_worst_pos, now.origin.distance_to(_prev.origin))
	_worst_deg = maxf(_worst_deg, rad_to_deg((now.basis * _prev.basis.inverse()).get_rotation_quaternion().get_angle()))
	_prev = now


func run() -> void:
	_bike = _ride.bike
	_cam = _ride.camera
	_cam.accept_mouse = false
	_ride.hud.visible = false
	print("CAMERA review start")
	for spot in SPOTS:
		await _go_to(spot)
		await _views_and_glances(spot)
		if spot.name == "straight":
			await _behind_and_mouse(spot)
			await _head_from_outside()
			await _release_strip()
			await _measure_returns()
			await _measure_steps()
	await _sweep()
	print("CAMERA saved to ", _dir)
	get_tree().quit()


func _go_to(spot: Dictionary) -> void:
	_frozen = false
	_bike.enabled = true
	_autopilot = spot.get("autopilot", false)
	_bike.teleport_to_drop(spot.drop)
	_bike.rider.reserve_j = _bike.rider.capacity_j()
	_riding = true
	await _physics_frames(int(spot.ride_s * 60.0))
	_riding = false
	_release_pedals()
	_bike.enabled = false
	_bike.previous_state = _bike.state
	_frozen = true
	await _frames(SETTLE_FRAMES)


## Where the rider's head is in the bike's own frame (right, up, forward): what the look pivot and the bars eye are set from.
func _print_head() -> void:
	var skeleton: Skeleton3D = _bike.visual.rider.find_children("*", "Skeleton3D", true, false)[0]
	var head := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
	var local := _bike.to_local(head)
	print("CAMERA head in bike frame: right %.2f up %.2f forward %.2f" % [local.x, local.y, -local.z])


func _views_and_glances(spot: Dictionary) -> void:
	_print_head()
	for v in 3:
		await _show_view(v)
		await _shot("%s_%s_rest" % [spot.name, VIEW_NAMES[v]])
		for side in ["left", "right"]:
			Input.action_press("glance_" + side)
			await _frames(50)
			await _shot("%s_%s_glance_%s" % [spot.name, VIEW_NAMES[v], side])
			Input.action_release("glance_" + side)
			await _frames(SETTLE_FRAMES)
	await _show_view(0)


func _behind_and_mouse(spot: Dictionary) -> void:
	for v in 3:
		await _show_view(v)
		Input.action_press("look_behind")
		await _frames(70)
		await _shot("%s_%s_behind" % [spot.name, VIEW_NAMES[v]])
		Input.action_release("look_behind")
		await _frames(SETTLE_FRAMES)
	await _show_view(0)
	for look in MOUSE_LOOKS:
		_cam.look.look_by(deg_to_rad(look[0]), deg_to_rad(look[1]))
		await _frames(40)
		await _shot("mouse_chase_yaw%+d_pitch%+d" % [look[0], look[1]])
		await _frames(240)
	await _show_view(2)
	_cam.look.look_by(deg_to_rad(60.0), deg_to_rad(15.0))
	await _frames(40)
	await _shot("mouse_bars_yaw+60_pitch+15")
	await _frames(240)
	await _show_view(0)


## The rider from outside while he looks over each shoulder and behind: the head turn itself.
func _head_from_outside() -> void:
	for look in [["ahead", ""], ["left", "glance_left"], ["right", "glance_right"], ["behind", "look_behind"]]:
		if look[1] != "":
			Input.action_press(look[1])
		await _frames(70)
		for view in ["side", "front34", "top"]:
			_cam.fixed_view = _external(view)
			await _shot("head_%s_%s" % [look[0], view])
		_cam.fixed_view = null
		if look[1] != "":
			Input.action_release(look[1])
		await _frames(SETTLE_FRAMES)


## A mouse look held a moment, then let go: frames at times after the last input.
func _release_strip() -> void:
	_cam.look.look_by(deg_to_rad(80.0), deg_to_rad(15.0))
	var start := Engine.get_process_frames()
	for time_s in STRIP_TIMES_S:
		while (Engine.get_process_frames() - start) / 60.0 < time_s:
			await get_tree().process_frame
		var yaw := rad_to_deg(_cam.look.yaw())
		await _shot("strip_t%.2fs_yaw%+.0f" % [(Engine.get_process_frames() - start) / 60.0, yaw])
	await _frames(SETTLE_FRAMES)


## Seconds for the view to come back to within two degrees, after a mouse look, a glance and a look behind.
func _measure_returns() -> void:
	var hold: float = _ride.tuning.look_hold_s
	_cam.look.look_by(deg_to_rad(80.0), deg_to_rad(15.0))
	var t := await _until_returned(0.5)
	print("CAMERA return mouse look 80 deg yaw 15 deg pitch: %.2f s after the last input (%.2f s after the hold)" % [t, t - hold])
	Input.action_press("glance_right")
	await _frames(80)
	Input.action_release("glance_right")
	t = await _until_returned(0.0)
	print("CAMERA return glance right: %.2f s after release" % t)
	Input.action_press("look_behind")
	await _frames(100)
	Input.action_release("look_behind")
	t = await _until_returned(0.0)
	print("CAMERA return look behind: %.2f s after release" % t)
	await _frames(SETTLE_FRAMES)


## Frames until yaw and pitch are within two degrees, counted from `after` seconds in.
func _until_returned(after: float) -> float:
	var frames := 0
	await _frames(int(after * 60.0))
	frames += int(after * 60.0)
	while frames < 900:
		if absf(_cam.look.yaw()) < RETURNED_RAD and absf(_cam.look.pitch()) < RETURNED_RAD:
			break
		await get_tree().process_frame
		frames += 1
	return frames / 60.0


## The largest one-frame jump of the camera through each kind of change.
func _measure_steps() -> void:
	await _track("view step chase to close to bars to chase", func() -> void:
		for i in 3:
			_cam.look.next_view()
			await _frames(90))
	await _track("glance left then right", func() -> void:
		Input.action_press("glance_left")
		await _frames(60)
		Input.action_release("glance_left")
		Input.action_press("glance_right")
		await _frames(60)
		Input.action_release("glance_right")
		await _frames(90))
	await _track("look behind and release", func() -> void:
		Input.action_press("look_behind")
		await _frames(80)
		Input.action_release("look_behind")
		await _frames(120))
	await _track("look behind from the bars view", func() -> void:
		_cam.look.next_view()
		_cam.look.next_view()
		await _frames(60)
		Input.action_press("look_behind")
		await _frames(80)
		Input.action_release("look_behind")
		await _frames(120)
		_cam.look.next_view()
		await _frames(60))
	await _track("mouse swing 1.5 turns at 20 degrees a frame, then release", func() -> void:
		for i in 27:
			_cam.look.look_by(deg_to_rad(20.0), 0.0)
			await get_tree().process_frame
		await _frames(300))
	await _show_view(0)


func _track(label: String, action: Callable) -> void:
	_prev = _cam.global_transform
	_worst_pos = 0.0
	_worst_deg = 0.0
	_tracking = true
	await action.call()
	_tracking = false
	print("CAMERA step %s: largest one-frame move %.3f m, %.2f deg" % [label, _worst_pos, _worst_deg])


## Every view in every look direction at many places: never under the ground, never inside a building.
func _sweep() -> void:
	var places: Array[Array] = []
	for i in SWEEP_DROPS:
		places.append(["drop", i])
	for s in SWEEP_ROUTE_M:
		places.append(["route", s])
	for p in SWEEP_SPOTS:
		places.append(["spot", p])
	var checked := 0
	var under := 0
	var inside := 0
	var world: WorldBuilder = _ride.world
	for place in places:
		_place(place)
		_frozen = true
		await _frames(SETTLE_FRAMES)
		for v in 3:
			await _show_view(v)
			var aimed := Vector2.ZERO
			for yaw in SWEEP_YAWS_DEG:
				for pitch in SWEEP_PITCHES_DEG:
					var want := Vector2(deg_to_rad(yaw), deg_to_rad(pitch))
					_cam.look.look_by(want.x - aimed.x, want.y - aimed.y)
					aimed = want
					await _frames(14)
					var p := _cam.global_position
					var ground: float = world.visual_y(world.height_field.height_at(p.x, p.z)) + _ride.tuning.cam_clearance_m
					if p.y < ground - 0.01:
						under += 1
						print("CAMERA UNDER ground at ", place, " view ", VIEW_NAMES[v], " yaw ", yaw, " pitch ", pitch)
					var query := PhysicsPointQueryParameters3D.new()
					query.position = p
					query.exclude = [_bike.get_rid()]
					if not _cam.get_world_3d().direct_space_state.intersect_point(query, 1).is_empty():
						inside += 1
						print("CAMERA INSIDE a collider at ", place, " view ", VIEW_NAMES[v], " yaw ", yaw, " pitch ", pitch)
					checked += 1
			await _frames(240)
		await _show_view(0)
	print("CAMERA sweep: %d camera positions at %d places: %d under the ground, %d inside a building" % [checked, places.size(), under, inside])


func _place(place: Array) -> void:
	match place[0]:
		"drop":
			_bike.teleport_to_drop(place[1])
		"route":
			var route: Route = _ride.world.route
			var p := route.point_at(place[1])
			_bike.place_at(p.x, p.z, route.heading_at(place[1]))
		_:
			_bike.place_at(place[1][0], place[1][1], place[1][2])
	_bike.state.speed = 9.0
	_bike.previous_state = _bike.state


func _show_view(v: int) -> void:
	while _cam.look.view != v:
		_cam.look.next_view()
	await _frames(SETTLE_FRAMES)


## A camera outside the bike, in the bike's frame: side-on, front three-quarter, or from above.
func _external(view: String) -> Transform3D:
	var origin := _bike.global_position + Vector3(0.0, 1.0, 0.0)
	var right := _bike.global_transform.basis.x
	var forward := -_bike.global_transform.basis.z
	var eye: Vector3
	match view:
		"side":
			origin = _bike.global_position + forward * 0.1 + Vector3(0.0, 1.25, 0.0)
			eye = origin + right * 1.6
		"front34":
			origin = _bike.global_position + Vector3(0.0, 1.25, 0.0)
			eye = origin + forward * 1.3 + right * 0.7 + Vector3(0.0, 0.15, 0.0)
		_:
			origin = _bike.global_position + forward * 0.05 + Vector3(0.0, 1.2, 0.0)
			eye = origin + Vector3(0.0, 1.5, 0.0) - forward * 0.35
	return Transform3D(Basis.looking_at(origin - eye, forward if view == "top" else Vector3.UP), eye)


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_count += 1
	get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [_dir, _count, label])
	print("CAMERA shot ", label)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _physics_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _release_pedals() -> void:
	for action in ["pedal", "brake", "steer_left", "steer_right"]:
		Input.action_release(action)
