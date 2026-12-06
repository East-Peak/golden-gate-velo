class_name BikeModel
extends RefCounted
## The bike, as a pure function: step(state, input, ground, tuning, dt) -> new state, at a fixed
## 60 Hz. Nothing snaps: keys are smoothed, lean is a damped spring toward the steer target, and
## every feet-down change eases in.
##
## Riding: power fights rolling drag, air drag and gravity (with a climb-help scale); the drive force
## is capped at launch. Below a few m/s the bike steers like a bike (wheelbase and steer angle); as
## speed builds that blends into lean steering (yaw rate = g tan(lean) / v). Past the grip limit it
## scrubs speed and runs wide instead of falling.
##
## Feet down: at a standstill the bars pivot the bike in place, blending into riding as it moves.
## Brake held once stopped walks the bike backward. A stopped bike that cannot climb where it points
## rolls back once the ground is steeper than a foot can hold. The scene moves the body and may
## overwrite position and speed with what collisions allowed.

const GRAVITY := 9.81
const AIR_DENSITY := 1.2
const MIN_DRIVE_SPEED := 0.5  # avoids dividing power by zero; the force cap rules below this
const MIN_YAW_SPEED := 0.5
const MIN_CRANKING_WATTS := 5.0
const MIN_PEDALING_CADENCE_RPM := 45.0  # legs turn over a little even before the wheel catches up
const MAX_SCRUB_EXCESS := 2.0
const LAUNCH_BOOST_MAX_GRADE := 0.03  # launch help is for flat starts; climbs are earned
const STAND_UP_BAND := 0.004  # rad^2: width of the smooth switch between roll-in and stand-up springs
const FOOT_RATE_FLOOR := 0.2  # m/s^2: lets the feet ease arrive in finite time instead of forever


static func step(s: BikeState, inp: BikeInput, g: BikeGround, t: Tuning, dt: float) -> BikeState:
	var n := s.duplicate()
	_smooth_steer(n, inp, t, dt)
	_lean_spring(n, t, dt)
	var excess := _yaw(n, g, t)
	_accelerate(n, inp, g, t, dt, excess)
	_move(n, dt)
	_spin(n, inp, t, dt)
	n.feet_down = n.speed < 0.0 or (n.speed < t.feet_down_speed_ms and inp.watts < MIN_CRANKING_WATTS)
	return n


## The bars follow the ask through two first-order stages, so they start moving gently and arrive
## gently. Keys are all-or-nothing and get the longer time constant; a stick is analog and gets a
## lighter one, the same at every deflection, so a slammed stick still cannot step anything.
static func _smooth_steer(n: BikeState, inp: BikeInput, t: Tuning, dt: float) -> void:
	var target := clampf(inp.steer, -1.0, 1.0)
	var tau := t.steer_key_smooth_s if inp.device == BikeInput.Device.KEYS else t.steer_stick_smooth_s
	var a := 1.0 - exp(-dt / tau)
	n.steer_in += (target - n.steer_in) * a
	n.steer += (n.steer_in - n.steer) * a


static func authority(speed: float, t: Tuning) -> float:
	return lerpf(1.0, t.high_speed_authority, clampf(speed / t.authority_speed_ms, 0.0, 1.0))


static func lean_target(steer: float, speed: float, t: Tuning) -> float:
	var at_speed := clampf(speed / t.low_speed_blend_end_ms, 0.0, 1.0)
	return steer * authority(speed, t) * deg_to_rad(t.max_lean_deg) * at_speed


## A damped spring (semi-implicit Euler, stable at 60 Hz) whose push is softly capped. Standing up
## uses a quicker frequency than rolling in; the switch is a smoothstep on lean * (lean - target),
## which is positive when the bike is heading back upright.
static func _lean_spring(n: BikeState, t: Tuning, dt: float) -> void:
	var target := lean_target(n.steer, n.speed, t)
	var standing := smoothstep(-STAND_UP_BAND, STAND_UP_BAND, n.lean * (n.lean - target))
	var w := TAU * lerpf(t.lean_roll_in_hz, t.lean_stand_up_hz, standing)
	var acc := w * w * (target - n.lean) - 2.0 * t.lean_damping * w * n.lean_vel
	var cap := deg_to_rad(t.lean_max_accel_dps2)
	n.lean_vel += cap * tanh(acc / cap) * dt
	n.lean += n.lean_vel * dt


## Sets heading rate; returns how far over the grip limit the demand was (0 when inside it).
static func _yaw(n: BikeState, g: BikeGround, t: Tuning) -> float:
	var v := n.speed
	var from_lean := GRAVITY * tan(n.lean) / maxf(v, MIN_YAW_SPEED)
	var from_bars := maxf(v, 0.0) * tan(n.steer * deg_to_rad(t.max_steer_angle_deg)) / t.wheelbase_m
	var riding := lerpf(from_bars, from_lean, smoothstep(t.low_speed_blend_start_ms, t.low_speed_blend_end_ms, v))
	var pivot := n.steer * deg_to_rad(t.pivot_rate_dps)
	var rate := lerpf(pivot, riding, smoothstep(0.0, t.pivot_fade_ms, v))
	var grip := t.grip_mu * GRAVITY * (1.0 if Surface.is_paved(g.surface) else t.offroad_grip_scale)
	var demand := absf(rate * v)
	var excess := 0.0
	if demand > grip:
		excess = minf(demand / grip - 1.0, MAX_SCRUB_EXCESS)
		rate = signf(rate) * grip / absf(v)
	n.yaw_rate = rate
	return excess


static func _accelerate(
	n: BikeState, inp: BikeInput, g: BikeGround, t: Tuning, dt: float, grip_excess: float
) -> void:
	var v := n.speed
	var paved := Surface.is_paved(g.surface)
	var brake := clampf(inp.brake, 0.0, 1.0)
	var slope := atan(g.grade)
	var gravity_scale := t.climb_gravity_scale if g.grade > 0.0 else t.descent_gravity_scale
	var gravity := t.mass_kg * GRAVITY * sin(slope) * gravity_scale
	var rolling := t.mass_kg * GRAVITY * cos(slope) * (t.crr if paved else t.offroad_crr)
	var air := 0.5 * AIR_DENSITY * t.cda_m2 * v * v
	var net := _drive(maxf(v, 0.0), inp, g, t, paved) - air - gravity
	var goes := net > rolling  # pedaling (or the slope) would move a stopped bike forward
	if v > 0.0 or (v == 0.0 and brake == 0.0 and goes):
		var accel := (net - rolling) / t.mass_kg - brake * t.brake_decel_ms2 - t.scrub_decel_ms2 * grip_excess
		n.speed = maxf(0.0, v + accel * dt)
		return
	n.speed = _ease_feet(v, _feet_target(brake, goes, g.grade, t), t, dt)


static func _drive(v: float, inp: BikeInput, g: BikeGround, t: Tuning, paved: bool) -> float:
	if inp.watts <= 0.0:
		return 0.0
	var launch := 1.0
	if paved:
		launch += t.launch_boost * maxf(0.0, 1.0 - v / t.launch_boost_speed_ms) * maxf(0.0, 1.0 - g.grade / LAUNCH_BOOST_MAX_GRADE)
	return minf(inp.watts * launch / maxf(v, MIN_DRIVE_SPEED), t.launch_force_n)


## Where the feet take a stopped or backing bike: walking back while the brake is held, rolling back
## (strength growing smoothly with the grade) when it cannot go forward up ground too steep to hold.
static func _feet_target(brake: float, goes: bool, grade: float, t: Tuning) -> float:
	var target := -t.walk_back_speed_ms * brake
	if not goes:
		var steep := smoothstep(t.hold_grade, t.hold_grade + t.rollback_grade_span, grade)
		target = minf(target, -t.rollback_speed_ms * steep)
	return target


static func _ease_feet(v: float, target: float, t: Tuning, dt: float) -> float:
	return move_toward(v, target, (absf(target - v) / t.foot_ease_s + FOOT_RATE_FLOOR) * dt)


static func _move(n: BikeState, dt: float) -> void:
	var mid := n.heading + n.yaw_rate * dt * 0.5
	n.x += sin(mid) * n.speed * dt
	n.z -= cos(mid) * n.speed * dt
	n.heading = wrapf(n.heading + n.yaw_rate * dt, -PI, PI)


static func _spin(n: BikeState, inp: BikeInput, t: Tuning, dt: float) -> void:
	n.wheel = fposmod(n.wheel + n.speed / Drivetrain.WHEEL_RADIUS_M * dt, TAU)
	if inp.watts < MIN_CRANKING_WATTS or n.speed < 0.0:
		n.cadence_rpm = 0.0
		return
	n.cadence_rpm = maxf(Drivetrain.cadence_rpm(n.speed, t.cadence_rpm), MIN_PEDALING_CADENCE_RPM)
	n.crank = fposmod(n.crank + n.cadence_rpm / 60.0 * TAU * dt, TAU)
