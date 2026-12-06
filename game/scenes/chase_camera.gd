class_name ChaseCamera
extends Camera3D
## Follows the bike with lag, looks ahead into the corner as the turn rate grows, widens the view a
## little with speed, rolls with a share of the lean through its own lag (CameraLean: softly capped,
## so the horizon stays readable), sits a little outside the turn so the bike leans into the corner
## ahead of it, and never ends up inside terrain or a building. Every number comes from Tuning.

const LEVEL_CHECK_UP := 1.4
const SPEED_FOR_FULL_FOV := 20.0
const AIM_DISTANCE_M := 8.0
const WALL_PUSH_M := 0.25

var target: BikeController
var _tuning: Tuning
var _world: WorldBuilder
var _heading: float = 0.0
var _lean: float = 0.0  # the bike's lean, through the camera's own lag
var _position: Vector3
var _started := false
var fixed_view: Variant = null  # review override: a Transform3D that replaces the chase view


func setup(tuning: Tuning, world: WorldBuilder, bike: BikeController) -> void:
	_tuning = tuning
	_world = world
	target = bike
	near = 0.25
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # moved in _process from the interpolated bike
	far = 14000.0
	make_current()
	bike.respawned.connect(func() -> void: _started = false)


func _process(dt: float) -> void:
	if fixed_view != null:
		global_transform = fixed_view
		return
	var s := target.state
	var anchor := target.get_global_transform_interpolated().origin
	if not _started:
		_heading = s.heading
		_lean = s.lean
		_started = true
		_position = anchor
		_position = _desired_position(anchor)
	_heading = lerp_angle(_heading, s.heading, _alpha(dt, _tuning.cam_heading_lag_s))
	_lean = CameraLean.follow(_lean, s.lean, _tuning.cam_roll_lag_s, dt)
	_position = _position.lerp(_desired_position(anchor), _alpha(dt, _tuning.cam_follow_lag_s))
	var cam_pos := _keep_clear(anchor, _position)
	var ahead := clampf(s.yaw_rate * _tuning.cam_look_ahead_s, -deg_to_rad(_tuning.cam_look_ahead_max_deg), deg_to_rad(_tuning.cam_look_ahead_max_deg))
	var aim_dir := Vector3(sin(_heading + ahead), 0.0, -cos(_heading + ahead))
	var aim := anchor + aim_dir * AIM_DISTANCE_M + Vector3(0.0, _tuning.cam_look_height_m, 0.0)
	look_at_from_position(cam_pos, aim, Vector3.UP)
	rotate_object_local(Vector3.BACK, CameraLean.roll(_lean, _tuning))
	fov = _tuning.cam_fov_deg + _tuning.cam_fov_speed_gain_deg * clampf(s.speed / SPEED_FOR_FULL_FOV, 0.0, 1.0)


func _desired_position(anchor: Vector3) -> Vector3:
	var ahead := Vector3(sin(_heading), 0.0, -cos(_heading))
	var right := Vector3(cos(_heading), 0.0, sin(_heading))
	var side := right * CameraLean.lateral(_lean, _tuning)
	return anchor - ahead * _tuning.cam_distance_m + side + Vector3(0.0, _tuning.cam_height_m, 0.0)


## Lifts the camera above the displayed terrain and pulls it in front of any wall in the way.
func _keep_clear(anchor: Vector3, pos: Vector3) -> Vector3:
	var ground := _world.visual_y(_world.height_field.height_at(pos.x, pos.z)) + _tuning.cam_clearance_m
	pos.y = maxf(pos.y, ground)
	var from := anchor + Vector3(0.0, LEVEL_CHECK_UP, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, pos)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		pos = hit.position + hit.normal * WALL_PUSH_M
	return pos


static func _alpha(dt: float, tau: float) -> float:
	return 1.0 if tau <= 0.0001 else 1.0 - exp(-dt / tau)
