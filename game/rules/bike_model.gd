class_name BikeModel
extends RefCounted
## The bike, as a pure function: step(state, input, ground, tuning, dt) -> new state, at a fixed
## 60 Hz. Power fights rolling drag, air drag and gravity (with a climb-help scale); the drive
## force is capped at launch. Below a few m/s the bike steers like a bike (wheelbase and steer
## angle); as speed builds that blends into lean steering (yaw rate = g tan(lean) / v). Past the
## grip limit it scrubs speed and runs wide instead of falling. The scene moves the body and may
## overwrite position and speed with what collisions allowed.

const GRAVITY := 9.81
const AIR_DENSITY := 1.2
const MIN_DRIVE_SPEED := 0.5  # avoids dividing power by zero; the force cap rules below this
const MIN_YAW_SPEED := 0.5
const MIN_CRANKING_WATTS := 5.0
const MIN_PEDALING_CADENCE_RPM := 45.0  # legs turn over a little even before the wheel catches up
const MAX_SCRUB_EXCESS := 2.0
const LAUNCH_BOOST_MAX_GRADE := 0.03  # launch help is for flat starts; climbs are earned


static func step(s: BikeState, inp: BikeInput, g: BikeGround, t: Tuning, dt: float) -> BikeState:
	var n := s.duplicate()
	_smooth_steer(n, inp, t, dt)
	_lean_toward_target(n, t, dt)
	var excess := _yaw(n, g, t)
	_accelerate(n, inp, g, t, dt, excess)
	_move(n, dt)
	_spin(n, inp, t, dt)
	return n


static func _smooth_steer(n: BikeState, inp: BikeInput, t: Tuning, dt: float) -> void:
	var target := clampf(inp.steer, -1.0, 1.0)
	var pressing := absf(target) > absf(n.steer) and (n.steer * target >= 0.0)
	var rate := (t.steer_press_rate if pressing else t.steer_release_rate) * dt
	n.steer = move_toward(n.steer, target, rate)


static func _authority(speed: float, t: Tuning) -> float:
	return lerpf(1.0, t.high_speed_authority, clampf(speed / t.authority_speed_ms, 0.0, 1.0))


static func _lean_toward_target(n: BikeState, t: Tuning, dt: float) -> void:
	var at_speed := clampf(n.speed / t.low_speed_blend_end_ms, 0.0, 1.0)
	var target := n.steer * _authority(n.speed, t) * deg_to_rad(t.max_lean_deg) * at_speed
	n.lean = move_toward(n.lean, target, deg_to_rad(t.lean_rate_dps) * dt)


## Sets heading rate; returns how far over the grip limit the demand was (0 when inside it).
static func _yaw(n: BikeState, g: BikeGround, t: Tuning) -> float:
	var v := maxf(n.speed, MIN_YAW_SPEED)
	var from_lean := GRAVITY * tan(n.lean) / v
	var from_bars := n.speed * tan(n.steer * deg_to_rad(t.max_steer_angle_deg)) / t.wheelbase_m
	var blend := smoothstep(t.low_speed_blend_start_ms, t.low_speed_blend_end_ms, n.speed)
	var rate := lerpf(from_bars, from_lean, blend)
	var grip := t.grip_mu * GRAVITY * (1.0 if Surface.is_paved(g.surface) else t.offroad_grip_scale)
	var demand := absf(rate) * n.speed
	var excess := 0.0
	if demand > grip:
		excess = minf(demand / grip - 1.0, MAX_SCRUB_EXCESS)
		rate = signf(rate) * grip / n.speed
	n.yaw_rate = rate
	return excess


static func _accelerate(
	n: BikeState, inp: BikeInput, g: BikeGround, t: Tuning, dt: float, grip_excess: float
) -> void:
	var v := n.speed
	var launch := 1.0
	if Surface.is_paved(g.surface):
		launch += t.launch_boost * maxf(0.0, 1.0 - v / t.launch_boost_speed_ms) * maxf(0.0, 1.0 - g.grade / LAUNCH_BOOST_MAX_GRADE)
	var drive := minf(inp.watts * launch / maxf(v, MIN_DRIVE_SPEED), t.launch_force_n)
	if inp.watts <= 0.0:
		drive = 0.0
	var slope := sin(atan(g.grade))
	var gravity_scale := t.climb_gravity_scale if g.grade > 0.0 else t.descent_gravity_scale
	var gravity := t.mass_kg * GRAVITY * slope * gravity_scale
	var rolling := t.mass_kg * GRAVITY * cos(atan(g.grade)) * (t.crr if Surface.is_paved(g.surface) else t.offroad_crr)
	var air := 0.5 * AIR_DENSITY * t.cda_m2 * v * v
	var net := drive - air - gravity
	var accel := 0.0
	if v > 0.0 or net > rolling:
		accel = (net - rolling) / t.mass_kg
	accel -= clampf(inp.brake, 0.0, 1.0) * t.brake_decel_ms2
	accel -= t.scrub_decel_ms2 * grip_excess
	n.speed = maxf(0.0, v + accel * dt)


static func _move(n: BikeState, dt: float) -> void:
	var mid := n.heading + n.yaw_rate * dt * 0.5
	n.x += sin(mid) * n.speed * dt
	n.z -= cos(mid) * n.speed * dt
	n.heading = wrapf(n.heading + n.yaw_rate * dt, -PI, PI)


static func _spin(n: BikeState, inp: BikeInput, t: Tuning, dt: float) -> void:
	n.wheel = fposmod(n.wheel + n.speed / Drivetrain.WHEEL_RADIUS_M * dt, TAU)
	if inp.watts < MIN_CRANKING_WATTS:
		n.cadence_rpm = 0.0
		return
	n.cadence_rpm = maxf(Drivetrain.cadence_rpm(n.speed, t.cadence_rpm), MIN_PEDALING_CADENCE_RPM)
	n.crank = fposmod(n.crank + n.cadence_rpm / 60.0 * TAU * dt, TAU)
