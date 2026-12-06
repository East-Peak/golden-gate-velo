class_name ChaseCamera
extends Camera3D
## Follows the bike with lag, looks ahead into the corner as the turn rate grows, widens the view a
## little with speed, rolls with a share of the lean through its own lag (CameraLean: softly capped,
## so the horizon stays readable), sits a little outside the turn so the bike leans into the corner
## ahead of it, and never ends up inside terrain or a building. It reads the bike's state blended
## between physics ticks by the same fraction as the bike's interpolated position, so at any frame
## rate nothing steps at 60 Hz or leads the bike. Every number comes from Tuning.

const LEVEL_CHECK_UP := 1.4
const SPEED_FOR_FULL_FOV := 20.0
const AIM_DISTANCE_M := 8.0
const WALL_PUSH_M := 0.25

var target: BikeController
var _tuning: Tuning
var _world: WorldBuilder
var _heading: float = 0.0
var _lean: float = 0.0  # the bike's lean, through the camera's own lag
var _ahead: float = 0.0  # radians the camera aims into the turn, filtered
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
	var s := target.display_state()  # blended by the same fraction as the interpolated anchor
	var anchor := target.get_global_transform_interpolated().origin
	if not _started:
		_heading = s.heading
		_lean = s.lean
		_ahead = CameraLean.look_ahead(s.yaw_rate, _tuning)
		_started = true
		_position = anchor
		_position = _desired_position(anchor)
	_heading = lerp_angle(_heading, s.heading, _alpha(dt, _tuning.cam_heading_lag_s))
	_lean = CameraLean.follow(_lean, s.lean, _tuning.cam_roll_lag_s, dt)
	_ahead = CameraLean.follow(_ahead, CameraLean.look_ahead(s.yaw_rate, _tuning), _tuning.cam_look_ahead_lag_s, dt)
	_position = _position.lerp(_desired_position(anchor), _alpha(dt, _tuning.cam_follow_lag_s))
	var cam_pos := _keep_clear(anchor, _position)
	var aim_dir := Vector3(sin(_heading + _ahead), 0.0, -cos(_heading + _ahead))
	var aim := anchor + aim_dir * AIM_DISTANCE_M + Vector3(0.0, _tuning.cam_look_height_m, 0.0)
	look_at_from_position(cam_pos, aim, Vector3.UP)
	rotate_object_local(Vector3.BACK, CameraLean.roll(_lean, _tuning))
	fov = _tuning.cam_fov_deg + _tuning.cam_fov_speed_gain_deg * clampf(s.speed / SPEED_FOR_FULL_FOV, 0.0, 1.0)


func _desired_position(anchor: Vector3) -> Vector3:
	var ahead := Vector3(sin(_heading), 0.0, -cos(_heading))
	var right := Vector3(cos(_heading), 0.0, sin(_heading))
	var side := right * CameraLean.lateral(_lean, _tuning)
	return anchor - ahead * _tuning.cam_distance_m + side + Vector3(0.0, _tuning.cam_height_m, 0.0)


## Keeps the camera in its room (CameraRoom: over the ground, or inside a tunnel's bore with the
## rider) and pulls it in front of any wall in the way.
func _keep_clear(anchor: Vector3, pos: Vector3) -> Vector3:
	var on := target.surface_hit
	var rider_y := _world.height_field.height_at(pos.x, pos.z) if on == null else on.y
	var deck_y := on.y if on != null and on.level == "bridge" else -INF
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
