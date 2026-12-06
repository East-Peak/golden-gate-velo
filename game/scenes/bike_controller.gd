class_name BikeController
extends CharacterBody3D
## Owns movement. Each physics tick: read the input actions (steering reads the raw stick or keys and
## shapes it through the stick curve), get watts from RiderPower, ask
## BikeModel for the next state, move the body against buildings, put it on the ground, and feed
## the resolved position and speed back into the model state (a wall kills speed; nothing tunnels).
## Effort always uses the TRUE grade from the unscaled HeightField; only the displayed height of
## the bike is exaggerated, through the world's visual_y(). The bike is on one surface at a time
## (RoadSurface: the ground, or a bridge or tunnel road it joined at a shared node), and height,
## grade, pitch, surface kind and the water check all read that one. On a tiled place it never
## reaches ground that is not loaded (EdgeStop), and every jump waits for its destination to load.

signal respawned

const BODY_RADIUS := 0.3
const BODY_HEIGHT := 1.7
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
var _body_shape: CollisionShape3D
var _surface := RoadSurface.new()
var surface_hit: RoadSurface.Hit  # the surface under the bike, as of the last placement
var edge_stop_ticks := 0  # ticks EdgeStop held the speed down short of ground that was not ready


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
	_body_shape = cs
	visual = BikeVisual.new(RiderFit.load_default(rider_variant), tuning)
	add_child(visual)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING


func _physics_process(dt: float) -> void:
	if not enabled:
		return
	_handle_teleport_actions()
	if not enabled:
		return  # a jump is waiting for its destination to load; this tick must not move the focus back
	previous_state = state
	var stick := Input.get_action_raw_strength("steer_right") - Input.get_action_raw_strength("steer_left")
	var steer := BikeInput.shape_stick(stick, _tuning)
	sprinting = Input.is_action_pressed("sprint") and rider.sprint_available()
	power_w = rider.step(Input.get_action_strength("pedal"), Input.is_action_pressed("sprint"), dt)
	grade = surface_hit.grade
	surface = surface_hit.kind
	var next := BikeModel.step(
		state, BikeInput.make(power_w, Input.get_action_strength("brake"), steer, steer_device), BikeGround.make(grade, surface), _tuning, dt
	)
	_stop_short_of_unloaded_ground(next)
	_move_and_resolve(next, dt)
	state = next
	_place_on_ground(dt)
	if _world.streamer != null:
		_world.streamer.focus = Vector2(state.x, state.z)
		_world.streamer.focus_velocity = state.forward() * state.speed
	if surface_hit.road_id == "" and _fell_in_water_or_off_map():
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


## Back to the road: the first of RespawnPlan's candidates (nearest road, then along it, then the
## route start) whose spot is clear of buildings, else the route start; on a tiled place, the first
## of those whose ground loads (the bike stays where it is if none does).
func respawn() -> void:
	var cands := RespawnPlan.candidates(_route, _hf, state.x, state.z, state.heading)
	var clear := cands.filter(func(c: Dictionary) -> bool: return _clear_of_buildings(c.x, c.z))
	if clear.is_empty() or clear[-1] != cands[-1]:
		clear.append(cands[-1])
	for c in clear:
		if await _load_destination(c.x, c.z):
			place_at(c.x, c.z, c.heading)
			return


## A jump on a tiled place waits, bike held, until the ground around the destination is ready;
## false if that ground failed to load (the caller must not put the bike there).
func _load_destination(x: float, z: float) -> bool:
	if _world.streamer == null or _world.ground_ready(x, z):
		return true
	var was := enabled
	enabled = false
	var ok := await _world.streamer.load_now(Vector2(x, z))
	enabled = was
	return ok


## Put the rider down on a road point, moved over to the right-hand lane where the road has one.
func place_in_lane(x: float, z: float, heading: float) -> void:
	var hit := _route.nearest_road(x, z)
	var half_width := hit.half_width if hit != null else 0.0
	var p := Lane.right_lane_point(x, z, heading, half_width)
	if await _load_destination(p.x, p.y):
		place_at(p.x, p.y, heading)


## Puts the bike at (x, z) on the ground, or on the bridge or tunnel road road_id.
func place_at(x: float, z: float, heading: float, road_id: String = "") -> void:
	state = BikeState.at(x, z, heading)
	previous_state = state
	rider.power_w = 0.0
	_surface.reset(road_id)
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


## On a bridge or in a tunnel the structure's own edges hold the bike (RoadSurface), so the walls
## of buildings above or below it are not in its way.
func _move_and_resolve(next: BikeState, dt: float) -> void:
	var before := Vector2(global_position.x, global_position.z)
	var wanted := Vector3(next.x - state.x, 0.0, next.z - state.z)
	if surface_hit != null and surface_hit.road_id != "":
		global_position += wanted
		return
	var hit := move_and_collide(wanted)
	if hit:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	var moved := Vector2(global_position.x, global_position.z) - before
	next.x = global_position.x
	next.z = global_position.z
	if hit:  # keep only the motion the wall allowed, forward or (walking back) backward
		var along := moved.dot(next.forward()) / dt
		next.speed = clampf(along, minf(next.speed, 0.0), maxf(next.speed, 0.0))


## Speed capped so the bike stops short of a tile that is not ready (tiled places only); the step
## just taken is shortened to match.
func _stop_short_of_unloaded_ground(next: BikeState) -> void:
	if _world.streamer == null or next.speed <= 0.0:
		return
	var reach := next.speed * next.speed / (2.0 * _tuning.brake_decel_ms2) + EdgeStop.MARGIN_M + 2.0 * EdgeStop.PROBE_M
	var d := EdgeStop.distance_to_unready(_world.streamer.grid, _world.streamer.is_ready, state.x, state.z, state.heading, reach)
	var cap := EdgeStop.speed_cap(d, _tuning.brake_decel_ms2)
	if next.speed > cap:
		edge_stop_ticks += 1
		var share := cap / next.speed
		next.x = state.x + (next.x - state.x) * share
		next.z = state.z + (next.z - state.z) * share
		next.speed = cap


func _place_on_ground(dt: float) -> void:
	var road_before := surface_hit.road_id if surface_hit != null else ""
	surface_hit = _surface.update(_route, _hf, state.x, state.z, state.heading)
	if surface_hit.held:
		state.x = surface_hit.x
		state.z = surface_hit.z
	if _world.streamer != null and surface_hit.road_id != road_before:
		_world.streamer.hold_road(surface_hit.road_id)
	var half_base := 0.5
	var y: float
	var pitch: float
	if surface_hit.road_id == "":
		var f := state.forward()
		var h_front := _world.visual_y(_hf.height_at(state.x + f.x * half_base, state.z + f.y * half_base))
		var h_rear := _world.visual_y(_hf.height_at(state.x - f.x * half_base, state.z - f.y * half_base))
		y = (h_front + h_rear) * 0.5
		pitch = atan2(h_front - h_rear, 2.0 * half_base)
	else:
		y = _world.visual_y(surface_hit.y)
		pitch = atan(_world.visual_y(surface_hit.grade))  # the displayed slope: rise is exaggerated, run is not
	global_position = Vector3(state.x, y, state.z)
	rotation = Vector3(0.0, -state.heading, 0.0)
	_pitch = pitch if dt == 0.0 else lerpf(_pitch, pitch, 1.0 - exp(-dt / PITCH_SMOOTH_S))
	visual.rotation = Vector3(_pitch, 0.0, -state.lean)
	visual.pose(state, power_w > 1.0, sprinting, grade, dt)


func _fell_in_water_or_off_map() -> bool:
	return _world.ground_ready(state.x, state.z) and not RespawnPlan.rideable(_route, _hf, state.x, state.z)


## Whether the body would stand at (x, z) without overlapping a building's walls.
func _clear_of_buildings(x: float, z: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _body_shape.shape
	q.transform = Transform3D(Basis(), Vector3(x, _world.visual_y(_hf.height_at(x, z)), z) + _body_shape.position)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
