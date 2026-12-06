class_name BikeController
extends CharacterBody3D
## Owns movement. Each physics tick: read the input actions (steering reads the raw stick or keys and
## shapes it through the stick curve), get watts from RiderPower, ask
## BikeModel for the next state, move the body against buildings, put it on the ground, and feed
## the resolved position and speed back into the model state (a wall kills speed; nothing tunnels).
## Effort always uses the TRUE grade from the unscaled HeightField; only the displayed height of
## the bike is exaggerated, through the world's visual_y().

signal respawned

const BODY_RADIUS := 0.3
const BODY_HEIGHT := 1.7
const SEA_LEVEL_RESPAWN_Y := 0.2
const PITCH_SMOOTH_S := 0.08

var state := BikeState.new()
var previous_state := BikeState.new()  # the state one physics tick ago, for the picture between ticks
var rider: RiderPower
var power_w: float = 0.0
var grade: float = 0.0
var surface: Surface.Kind = Surface.Kind.PAVED
var sprinting: bool = false
var visual: BikeVisual
var enabled: bool = true
## Which device steers, from the last steering event (the autopilot sets it for the device it stands in for).
var steer_device := BikeInput.Device.KEYS

var _tuning: Tuning
var _hf: HeightField
var _route: Route
var _world: WorldBuilder
var _pitch: float = 0.0


func setup(tuning: Tuning, world: WorldBuilder, rider_variant: String = "road_racer") -> void:
	_tuning = tuning
	_world = world
	_hf = world.height_field
	_route = world.route
	rider = RiderPower.new(tuning)
	var cs := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	cs.shape = capsule
	cs.position.y = BODY_HEIGHT * 0.5 + 0.1
	add_child(cs)
	visual = BikeVisual.new(RiderFit.load_default(rider_variant), tuning)
	add_child(visual)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING


func _physics_process(dt: float) -> void:
	if not enabled:
		return
	_handle_teleport_actions()
	previous_state = state
	var stick := Input.get_action_raw_strength("steer_right") - Input.get_action_raw_strength("steer_left")
	var steer := BikeInput.shape_stick(stick, _tuning)
	sprinting = Input.is_action_pressed("sprint") and rider.sprint_available()
	power_w = rider.step(Input.get_action_strength("pedal"), Input.is_action_pressed("sprint"), dt)
	grade = _hf.grade_along(state.x, state.z, state.heading)
	surface = _route.surface_at(state.x, state.z)
	var next := BikeModel.step(
		state, BikeInput.make(power_w, Input.get_action_strength("brake"), steer, steer_device), BikeGround.make(grade, surface), _tuning, dt
	)
	_move_and_resolve(next, dt)
	state = next
	_place_on_ground(dt)
	if _fell_in_water_or_off_map():
		respawn()


## The state as the picture shows it now: blended between the last two ticks by the same fraction
## physics interpolation uses for the body.
func display_state() -> BikeState:
	return BikeState.blend(previous_state, state, Engine.get_physics_interpolation_fraction())


func _input(event: InputEvent) -> void:
	if not (event.is_action("steer_left") or event.is_action("steer_right")):
		return
	if event is InputEventKey:
		steer_device = BikeInput.Device.KEYS
	elif event is InputEventJoypadMotion and absf(event.axis_value) > _tuning.stick_deadzone:
		steer_device = BikeInput.Device.STICK


## Back to the nearest road point, facing along it in the direction closest to the current heading.
func respawn() -> void:
	var x := clampf(state.x, _hf.x0, _hf.x0 + (_hf.cols - 1) * _hf.spacing)
	var z := clampf(state.z, _hf.z0, _hf.z0 + (_hf.rows - 1) * _hf.spacing)
	var hit := _route.nearest_road(x, z)
	if hit == null:
		return
	var heading := hit.heading
	if cos(heading - state.heading) < 0.0:
		heading += PI
	place_in_lane(hit.x, hit.z, wrapf(heading, -PI, PI))


## Put the rider down on a road point, moved over to the right-hand lane where the road has one.
func place_in_lane(x: float, z: float, heading: float) -> void:
	var hit := _route.nearest_road(x, z)
	var half_width := hit.half_width if hit != null else 0.0
	var p := Lane.right_lane_point(x, z, heading, half_width)
	place_at(p.x, p.y, heading)


func place_at(x: float, z: float, heading: float) -> void:
	state = BikeState.at(x, z, heading)
	previous_state = state
	rider.power_w = 0.0
	_place_on_ground(0.0)
	reset_physics_interpolation()
	respawned.emit()


func teleport_to_drop(index: int) -> void:
	if index >= 0 and index < _route.drops.size():
		var d: Dictionary = _route.drops[index]
		place_in_lane(d.x, d.z, deg_to_rad(d.heading_deg))


func _handle_teleport_actions() -> void:
	if Input.is_action_just_pressed("respawn"):
		respawn()
	for i in 5:
		if Input.is_action_just_pressed("drop_%d" % (i + 1)):
			teleport_to_drop(i)


func _move_and_resolve(next: BikeState, dt: float) -> void:
	var before := Vector2(global_position.x, global_position.z)
	var wanted := Vector3(next.x - state.x, 0.0, next.z - state.z)
	var hit := move_and_collide(wanted)
	if hit:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	var moved := Vector2(global_position.x, global_position.z) - before
	next.x = global_position.x
	next.z = global_position.z
	if hit:  # keep only the motion the wall allowed, forward or (walking back) backward
		var along := moved.dot(next.forward()) / dt
		next.speed = clampf(along, minf(next.speed, 0.0), maxf(next.speed, 0.0))


func _place_on_ground(dt: float) -> void:
	var half_base := 0.5
	var f := state.forward()
	var h_front := _world.visual_y(_hf.height_at(state.x + f.x * half_base, state.z + f.y * half_base))
	var h_rear := _world.visual_y(_hf.height_at(state.x - f.x * half_base, state.z - f.y * half_base))
	var y := (h_front + h_rear) * 0.5
	global_position = Vector3(state.x, y, state.z)
	rotation = Vector3(0.0, -state.heading, 0.0)
	var pitch := atan2(h_front - h_rear, 2.0 * half_base)
	_pitch = pitch if dt == 0.0 else lerpf(_pitch, pitch, 1.0 - exp(-dt / PITCH_SMOOTH_S))
	visual.rotation = Vector3(_pitch, 0.0, -state.lean)
	visual.pose(state, power_w > 1.0, sprinting, grade, dt)


func _fell_in_water_or_off_map() -> bool:
	if not _hf.contains(state.x, state.z):
		return true
	if Surface.is_paved(surface):
		return false
	return surface == Surface.Kind.WATER or _hf.height_at(state.x, state.z) <= SEA_LEVEL_RESPAWN_Y
