class_name ChaseCamera
extends Camera3D
## Follows the bike with lag, looks ahead into the corner as the turn rate grows, widens the view a
## little with speed, rolls with a share of the lean through its own lag (CameraLean: softly capped,
## so the horizon stays readable), sits a little outside the turn so the bike leans into the corner
## ahead of it, and never ends up inside terrain or a building. It reads the bike's state blended
## between physics ticks by the same fraction as the bike's interpolated position, so at any frame
## rate nothing steps at 60 Hz or leads the bike. Every number comes from Tuning.
## On top of that sits the look-around extra (LookAround, which holds all its rules): mouse, right
## stick, shoulder glances and looking behind swing the whole rig about the rider's head and ease
## back, V steps through the chase, close and bars views, and the rider's head follows the view. With
## nothing touched the extra adds exact zeros, so the automatic camera is what it always was.

const LEVEL_CHECK_UP := 1.4
const SPEED_FOR_FULL_FOV := 20.0
const AIM_DISTANCE_M := LookAround.AIM_DISTANCE_M
const WALL_PUSH_M := 0.25
const NEAR_M := 0.25

var target: BikeController
var _tuning: Tuning
var _world: WorldBuilder
var _heading: float = 0.0
var _lean: float = 0.0  # the bike's lean, through the camera's own lag
var _ahead: float = 0.0  # radians the camera aims into the turn, filtered
var _position: Vector3
var _started := false
var fixed_view: Variant = null  # review override: a Transform3D that replaces the chase view
var look: LookAround
var accept_mouse := true  # scripted runs turn this off, so a real mouse never changes their pictures
var look_blocked: Callable = func() -> bool: return false  # true while a panel needs the pointer


func setup(tuning: Tuning, world: WorldBuilder, bike: BikeController) -> void:
	_tuning = tuning
	_world = world
	target = bike
	look = LookAround.new(tuning)
	near = NEAR_M
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # moved in _process from the interpolated bike
	far = 14000.0
	make_current()
	bike.respawned.connect(func() -> void: _started = false)


func _process(dt: float) -> void:
	_step_look(dt)
	target.visual.rider.body.gaze = LookAround.head_gaze(look.yaw(), look.pitch(), _tuning)
	if fixed_view != null:
		global_transform = fixed_view
		return
	var frame := look.frame_offset()
	var rigid := look.rigidity()
	var s := target.display_state()  # blended by the same fraction as the interpolated anchor
	var anchor := target.get_global_transform_interpolated().origin
	if not _started:
		_heading = s.heading
		_lean = s.lean
		_ahead = CameraLean.look_ahead(s.yaw_rate, _tuning)
		_started = true
		_position = anchor
		_position = _desired_position(anchor, frame, rigid, s.lean)
	_heading = lerp_angle(_heading, s.heading, lerpf(_alpha(dt, _tuning.cam_heading_lag_s), 1.0, rigid))
	_lean = CameraLean.follow(_lean, s.lean, _tuning.cam_roll_lag_s, dt)
	_ahead = CameraLean.follow(_ahead, CameraLean.look_ahead(s.yaw_rate, _tuning), _tuning.cam_look_ahead_lag_s, dt)
	_position = _position.lerp(_desired_position(anchor, frame, rigid, s.lean), lerpf(_alpha(dt, _tuning.cam_follow_lag_s), 1.0, rigid))
	var aim_dir := Vector3(sin(_heading + _ahead), 0.0, -cos(_heading + _ahead))
	var aim := anchor + aim_dir * AIM_DISTANCE_M + Vector3(0.0, _tuning.cam_look_height_m + frame.z, 0.0)
	var cam_pos := _position
	var eyes_share := LookAround.eye_share(look.yaw(), rigid, _tuning)
	if look.yaw() != 0.0 or look.pitch() != 0.0:
		var pivot := target.visual.rider.head_position()
		var swing := _swing(aim_dir)
		var eyes := Vector3(sin(s.heading) * _tuning.look_eye_forward_m, _tuning.look_eye_up_m, -cos(s.heading) * _tuning.look_eye_forward_m)
		aim.y = lerpf(aim.y, pivot.y + _tuning.look_eye_up_m, eyes_share)  # from the eyes you look level, not down at your own hips
		cam_pos = pivot + swing * (_position - pivot).lerp(eyes, eyes_share)
		aim = pivot + swing * (aim - pivot)
	look_at_from_position(_keep_clear(anchor, cam_pos), aim, Vector3.UP)
	rotate_object_local(Vector3.BACK, lerpf(CameraLean.roll(_lean, _tuning), CameraLean.roll_of(s.lean, _tuning.view_bars_roll_fraction, _tuning.view_bars_roll_max_deg), rigid))
	near = lerpf(lerpf(NEAR_M, _tuning.view_bars_near_m, rigid), _tuning.look_eye_near_m, eyes_share)  # close to the bike the bar is nearer than the usual near plane
	fov = _tuning.cam_fov_deg + _tuning.cam_fov_speed_gain_deg * clampf(s.speed / SPEED_FOR_FULL_FOV, 0.0, 1.0) + look.fov_add_deg()


func _unhandled_input(event: InputEvent) -> void:
	var blocked: bool = look_blocked.call()
	if event.is_action_pressed("view_next") and not blocked:
		look.next_view()
	if not accept_mouse or blocked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var per_px := deg_to_rad(_tuning.look_mouse_deg_per_px)
		look.look_by(event.relative.x * per_px, -event.relative.y * per_px)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		free_mouse()
		get_viewport().set_input_as_handled()


## Gives the pointer back (Esc, a panel opening, the window losing focus).
func free_mouse() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Reads the look inputs and moves the look state; a panel that needs the pointer ignores all of it.
func _step_look(dt: float) -> void:
	var stick := Vector2.ZERO
	var glance := 0.0
	var behind := false
	if look_blocked.call():
		free_mouse()
	else:
		var v := Input.get_vector("look_left", "look_right", "look_up", "look_down")
		stick = Vector2(v.x, -v.y)
		glance = Input.get_axis("glance_left", "glance_right")
		behind = Input.is_action_pressed("look_behind")
	if dt > 0.0:
		look.step(dt, stick, glance, behind)


## The turn that swings the view about the pivot: yaw about the vertical, then pitch about the view's
## own right-hand side (a positive pitch looks up).
func _swing(aim_dir: Vector3) -> Basis:
	var turn := Basis(Vector3.UP, -look.yaw())
	var right := (turn * aim_dir).cross(Vector3.UP).normalized()
	return Basis(right, look.pitch()) * turn


## A view fixed to the bike (rigid 1) sits over the leaned stem; one that trails it slides outside the turn.
func _desired_position(anchor: Vector3, frame: Vector3, rigid: float, bike_lean: float) -> Vector3:
	var ahead := Vector3(sin(_heading), 0.0, -cos(_heading))
	var right := Vector3(cos(_heading), 0.0, sin(_heading))
	var height := _tuning.cam_height_m + frame.y
	var stem := CameraLean.over_stem(bike_lean, height)
	var side := right * CameraLean.lateral(_lean, _tuning) * (1.0 - rigid) + right * stem.x * rigid
	return anchor - ahead * (_tuning.cam_distance_m + frame.x) + side + Vector3(0.0, height - stem.y * rigid, 0.0)


## Keeps the camera in its room (CameraRoom: over the ground, or inside a tunnel's bore with the
## rider, never swung out through its walls), whatever the view or look direction, and pulls it in
## front of any wall in the way.
func _keep_clear(anchor: Vector3, pos: Vector3) -> Vector3:
	var on := target.surface_hit
	var rider_y := _world.height_field.height_at(pos.x, pos.z) if on == null else on.y
	var deck_y := on.y if on != null and on.level == "bridge" else -INF
	var bore := on.road_id if on != null and on.level == "tunnel" else ""
	var xz := CameraRoom.within_bore(_world.route, bore, Vector2(pos.x, pos.z), _tuning.cam_clearance_m)
	pos.x = xz.x
	pos.z = xz.y
	var room := CameraRoom.bounds(_world.route, _world.height_field, Vector2(pos.x, pos.z), rider_y, _tuning.tunnel_clear_height_m, _tuning.tunnel_min_clear_m, _tuning.cam_clearance_m, deck_y)
	pos.y = maxf(pos.y, _world.visual_y(room.x))
	if room.y < INF:
		pos.y = minf(pos.y, _world.visual_y(room.y))
	var from := anchor + Vector3(0.0, LEVEL_CHECK_UP, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, pos)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		pos = hit.position + hit.normal * WALL_PUSH_M
	return pos


static func _alpha(dt: float, tau: float) -> float:
	return 1.0 if tau <= 0.0001 else 1.0 - exp(-dt / tau)
