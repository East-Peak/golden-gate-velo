class_name RiderBody
extends RefCounted
## Where a rigged rider's body goes on the bike, every tick, from what the bike is doing. The bike
## supplies contact points (pedal spindles, grips, saddle); this works out the riding position from
## the fit file, eases every change through a Spring, and returns targets for the skeleton: torso
## and head rotations, the pelvis position, ankle and wrist targets with foot and hand rotations,
## and knee and elbow pole points for the two-bone IK. No nodes here.
##
## Rig space is the bike visual's local space: x right, y up, -z forward, ground at y = 0. Bone
## rotations are deltas applied to each bone's rest orientation in rig space. Signs: lean and the
## returned bike roll are positive to the right, as in BikeState.

const SEATED_POSES := ["hoods_cruise", "drops", "climb_seated_tops", "aero_tuck", "coast_corner"]
const STANDING_POSES := ["out_of_saddle_climb", "sprint_standing"]
const GRIP_KINDS := ["hood", "drop", "tops", "tuck"]
const SIDES := {"l": -1.0, "r": 1.0}
const SPINE := ["pelvis", "spine_01", "spine_02", "spine_03"]
## The spine's shares of the trunk's pitch add to this: a little more than one, so the chest curls
## on past the hip-to-shoulder line (and more pitch always brings the shoulders toward the hands,
## which the torso solve's bisection relies on).
const SPINE_CURL := 1.25
const PITCH_RANGE := Vector2(0.15, 1.75)  # radians forward of upright the trunk may take
const PITCH_BRACKETS := 16  # coarse steps across the range, to bracket the reach before bisecting
const PITCH_STEPS := 10  # 1.3 rad / 16 / 2^10: well under a tenth of a degree
const READY_CRANK := PI * 4.0 / 3.0  # stopped: right pedal up at about 2 o'clock, ready to push off
const WALK_SPEED_MS := -0.05  # slower than this (backward) is walking the bike
const POLE_DIST := 0.5
const NECK_SHARE := 0.15  # the neck mostly follows the back; the head does the looking up, so the crown stays in the chase view
const TUCK_ELBOW_IN := 0.8  # share of the elbows' outward bend taken away in a tuck
const TUCK_KNEE_IN := 0.12  # radians: knees in against the top tube in a tuck
const BAR_IN_PALM := 0.02  # the bar's center sits this far on the palm side of the knuckles
const STOP_FOOT_AHEAD_M := 0.05
const STOP_HIP_AHEAD_M := 0.03
const STOP_HIP_SHIFT_M := 0.03
const STOP_LEG_REACH := 0.97  # share of the leg's length: the standing leg is nearly straight
const STRADDLE_KNEE_OUT := 0.25  # radians: knees apart astride the top tube
const FOOT_ARC := Vector2(0.06, 0.10)  # out, up: a foot moving between pedal and ground clears the crank
const TOE_OUT := 0.12
const BRAKE_HEAD_UP_DEG := 10.0
const BRAKE_ARM_BRACE := 0.4  # share of elbow bend taken out when braced
const COAST_EFFORT := 0.1
const RIDE_EFFORT := 0.4
const CLIMB_EFFORT_PER_GRADE := 6.0
## Hand directions (wrist to knuckles) and palm normals for the right hand on each grip, fit axes.
const HAND_FRAME := {
	"hood": [Vector3(1.0, -0.35, -0.15), Vector3(0.0, -0.75, -0.65)],
	"drop": [Vector3(0.95, -0.3, -0.05), Vector3(0.1, 0.15, -1.0)],
	"tops": [Vector3(0.85, -0.2, -0.45), Vector3(0.0, -1.0, 0.0)],
	"tuck": [Vector3(0.9, 0.0, -0.4), Vector3(0.0, -1.0, 0.0)],
}
const FINGERS := ["index", "middle", "ring", "pinky", "thumb"]
## Curl of each finger's three joints (degrees, base to tip; 0 is straight along the hand) on each
## grip. Hoods: the hand drapes over the hood, index and middle fingers lie forward on the brake
## blade, ring and little finger wrap under, the thumb wraps round the inside. Drops: palm in the
## hook, index and middle reach forward to the blade, the others wrap the bar. Tops and tuck: an
## even, relaxed overhand wrap.
const FINGER_POSE := {
	"hood": {"index": Vector3(55, 25, 15), "middle": Vector3(60, 30, 15), "ring": Vector3(75, 80, 50), "pinky": Vector3(75, 80, 50), "thumb": Vector3(45, 45, 30)},
	"drop": {"index": Vector3(45, 40, 25), "middle": Vector3(50, 40, 25), "ring": Vector3(75, 80, 50), "pinky": Vector3(75, 75, 50), "thumb": Vector3(45, 40, 30)},
	"tops": {"index": Vector3(50, 60, 40), "middle": Vector3(50, 60, 40), "ring": Vector3(52, 60, 40), "pinky": Vector3(55, 60, 40), "thumb": Vector3(25, 30, 20)},
	"tuck": {"index": Vector3(50, 60, 40), "middle": Vector3(50, 60, 40), "ring": Vector3(52, 60, 40), "pinky": Vector3(55, 60, 40), "thumb": Vector3(25, 30, 20)},
}
const BRAKE_FINGERS := ["index", "middle"]
const BRAKE_SQUEEZE := Vector3(20, 25, 15)  # added to the brake fingers' curl at full braking

var scale: float
var thigh: float
var shank: float
var upper_arm: float
var forearm: float
var ankle_height: float
var pose_name := "hoods_cruise"
var feet_down := false
var _tuck := 0.0  # weight of the tuck in the current solve
var walking := false
## Where the rider is looking around, in radians (yaw right, pitch up), from LookAround.head_gaze. The head, neck and upper back turn to it.
var gaze := Vector2.ZERO

var _fit: RiderFit
var _t: Tuning
var _rest: Dictionary  # joint positions in rig space, scaled
var _poses: Dictionary  # name -> fit pose parameters
var _weights: Dictionary  # name -> Spring
var _knee_out: Dictionary  # side -> Spring (radians)
var _shift: Spring
var _head_yaw: Spring
var _head_roll: Spring
var _look: Spring  # the gaze, through its own spring
var _brake: Spring
var _effort: Spring
var _down: Dictionary  # side -> Spring (0 on the pedal, 1 on the ground)
var _breath_phase := 0.0
var _walk_phase := 0.0
var _prev_speed := 0.0
var _crank := 0.0


## rest: joint positions of the character's rest pose in rig space, unscaled, keyed by bone name
## (pelvis, spine_01..03, neck_01, Head, and per side: thigh, calf, foot, ball, clavicle, upperarm,
## lowerarm, hand, index_01, pinky_01, with _l / _r) and shoe_sole (the shoe's lowest point).
func _init(fit: RiderFit, tuning: Tuning, rest: Dictionary) -> void:
	_fit = fit
	_t = tuning
	var leg: float = rest.thigh_l.distance_to(rest.calf_l) + rest.calf_l.distance_to(rest.foot_l)
	scale = (fit.thigh + fit.shank) / leg
	for key in rest:
		_rest[key] = rest[key] * scale
	thigh = _rest.thigh_l.distance_to(_rest.calf_l)
	shank = _rest.calf_l.distance_to(_rest.foot_l)
	upper_arm = _rest.upperarm_l.distance_to(_rest.lowerarm_l)
	forearm = _rest.lowerarm_l.distance_to(_rest.hand_l)
	ankle_height = _rest.foot_l.y - _rest.shoe_sole.y
	for name in SEATED_POSES + STANDING_POSES:
		_poses[name] = fit.pose(name)
		_weights[name] = Spring.new(1.0 if name == pose_name else 0.0, 0.0)
	for side in SIDES:
		_knee_out[side] = Spring.new(0.0, 0.0)
		_down[side] = Spring.new(0.0, 0.0)
	_shift = Spring.new(0.0, 0.0)
	_head_yaw = Spring.new(0.0, 0.0)
	_head_roll = Spring.new(0.0, 0.0)
	_look = Spring.new(Vector2.ZERO, 0.0)
	_brake = Spring.new(0.0, 0.0)
	_effort = Spring.new(COAST_EFFORT, 0.0)
	_refresh_settle()


## A joint of the character's rest pose as it was handed in (rig space, unscaled).
func rest_joint(key: String) -> Vector3:
	return _rest[key] / scale


## The bike's roll under a standing rider: away from the driving foot, most when that pedal is
## forward (right foot at 3 o'clock: crank 1.5 pi, the bike leans left).
static func rock_angle(crank: float, amplitude: float) -> float:
	return amplitude * sin(crank)


## Moves every spring one tick from what the bike is doing and returns the roll the bike visual
## should add under the rider (rocking when standing, tilted onto the foot that is down).
## crank is the right crank angle as drawn. dt = 0 snaps (after a teleport).
func advance(state: BikeState, pedaling: bool, sprinting: bool, grade: float, crank: float, dt: float) -> float:
	_refresh_settle()
	_crank = crank
	var decel := (_prev_speed - state.speed) / dt if dt > 0.0 else 0.0
	_prev_speed = state.speed
	feet_down = state.feet_down
	walking = state.speed < WALK_SPEED_MS
	pose_name = _choose(state, pedaling, sprinting, grade)
	for name in _weights:
		_weights[name].step(1.0 if name == pose_name else 0.0, dt)
	_down.l.step(1.0 if feet_down else 0.0, dt)
	_down.r.step(1.0 if walking else 0.0, dt)
	if walking:
		_walk_phase += -state.speed * dt / (2.0 * _t.walk_stride_m) * TAU
	var turn := maxf(absf(rad_to_deg(state.lean)) / _t.knee_out_full_lean_deg, absf(rad_to_deg(state.yaw_rate)) / _t.knee_out_full_yaw_dps)
	turn = clampf(turn, 0.0, 1.0) * (0.0 if feet_down else 1.0)
	var knee := deg_to_rad(_t.knee_out_max_deg) * turn * (_t.knee_out_pedaling_share if pedaling else 1.0)
	_knee_out.r.step(knee if state.lean > 0.0 else 0.0, dt)
	_knee_out.l.step(knee if state.lean < 0.0 else 0.0, dt)
	_shift.step(deg_to_rad(_t.inside_shift_deg) * turn * signf(state.lean), dt)
	var head_max := deg_to_rad(_t.head_turn_max_deg)
	_head_yaw.step(clampf(state.yaw_rate * _t.head_turn_s, -head_max, head_max), dt)
	_head_roll.step(-state.lean * _t.head_level_share, dt)
	_look.step(gaze, dt)
	_brake.step(clampf(decel / _t.brake_full_decel_ms2, 0.0, 1.0) if state.speed > 0.0 else 0.0, dt)
	_effort.step(_effort_target(pedaling, sprinting, grade), dt)
	_breath_phase = fmod(_breath_phase + TAU * lerpf(_t.breath_easy_hz, _t.breath_hard_hz, _effort.value) * dt, TAU)
	var w := _normalized_weights()
	var rock: float = deg_to_rad(_t.sprint_rock_deg) * w.sprint_standing + deg_to_rad(_t.climb_rock_deg) * w.out_of_saddle_climb
	return rock_angle(crank, rock) - deg_to_rad(_t.stop_tilt_deg) * (_down.l.value - _down.r.value)


## Targets for the skeleton from the bike's contact points (rig-space transforms): pedal_l/r,
## grip_<kind>_<side>, saddle (the sit point; basis is the frame's) and upright (the bottom bracket
## without any roll). Returns positions (pelvis, hip_l/r, shoulder_l/r, ankle_l/r, wrist_l/r,
## knee_pole_l/r, elbow_pole_l/r), rotations (foot_l/r, hand_l/r), bones {name: rotation} and
## fingers {finger: per-joint curl in degrees}, the same for both hands.
func solve(contacts: Dictionary) -> Dictionary:
	var w := _normalized_weights()
	_tuck = w.aero_tuck
	var out := {}
	var grips := {}
	var hand_dirs := {}
	for side in SIDES:
		grips[side] = Vector3.ZERO
		hand_dirs[side] = [Vector3.ZERO, Vector3.ZERO]
	var hip := Vector3.ZERO
	var flex := 0.0
	var gaze := 0.0  # head pitch forward of upright the fit intends (torso angle plus neck extension)
	var saddle: Transform3D = contacts.saddle
	var upright: Transform3D = contacts.upright
	var sit := _fit.contact("saddle_sit")
	var grip_share := {}
	for name in w:
		var p: Dictionary = _poses[name]
		var k: float = w[name]
		if name in STANDING_POSES:
			hip += k * _standing_hip(upright)
		else:
			hip += k * (saddle * _fp2(p.hip - sit))
		flex += k * deg_to_rad(p.elbow_flexion_deg + _t.elbow_relax_deg)
		gaze += k * deg_to_rad(90.0 - p.torso_deg - p.neck_ext_deg)
		var kind := _fit.grip_kind(name)
		grip_share[kind] = grip_share.get(kind, 0.0) + k
		for side in SIDES:
			var grip: Transform3D = contacts["grip_%s_%s" % [kind, side]]
			grips[side] += k * grip.origin
			var frame: Array = HAND_FRAME[kind]
			var mirror := Vector3(1, 1, SIDES[side])
			hand_dirs[side][0] += k * (grip.basis * RiderFit.fp(frame[0] * mirror).normalized())
			hand_dirs[side][1] += k * (grip.basis * RiderFit.fp(frame[1] * mirror).normalized())
	var wrists := {}
	for side in SIDES:  # the hand closes around the bar from its outside: knuckles just past it
		var turn := _hand_turn(side, hand_dirs[side])
		out["hand_" + side] = turn
		var knuckles: Vector3 = (_rest["index_01_" + side] + _rest["pinky_01_" + side]) * 0.5 - _rest["hand_" + side]
		wrists[side] = grips[side] - turn * (_rest_palm(side) * BAR_IN_PALM) - turn * knuckles
	var stand: float = w.sprint_standing + w.out_of_saddle_climb
	hip += upright.basis.x * (_t.stand_sway_m * -sin(_crank) * stand)
	hip += saddle.basis.z * (_t.brake_hip_back_m * _brake.value * (1.0 - stand))
	hip = _within_leg_reach(hip, contacts)
	var ground := {}
	for side in SIDES:
		ground[side] = _ground_ankle(upright, side)
	var down: float = maxf(_down.l.value, _down.r.value)
	hip = hip.lerp(_stop_hip(upright, ground), down)
	flex *= (1.0 - BRAKE_ARM_BRACE * _brake.value) * (1.0 - _t.stop_arm_ease * down)
	gaze -= deg_to_rad(BRAKE_HEAD_UP_DEG) * _brake.value
	_solve_torso(out, hip, wrists, flex, gaze)
	for side in SIDES:
		_solve_leg(out, side, contacts["pedal_" + side], ground[side])
		_solve_arm(out, side, wrists[side])
	out.fingers = _fingers(grip_share)
	return out


## Settle times come from Tuning every step, so a slider or a reset reaches the live rider; each
## spring keeps its value and velocity.
func _refresh_settle() -> void:
	for name in _weights:
		_weights[name].settle_s = _t.body_pose_settle_s
	_effort.settle_s = _t.body_pose_settle_s
	for side in SIDES:
		_knee_out[side].settle_s = _t.body_lean_settle_s
		_down[side].settle_s = _t.foot_down_settle_s
	for spring: Spring in [_shift, _head_yaw, _head_roll, _brake]:
		spring.settle_s = _t.body_lean_settle_s
	_look.settle_s = _t.head_look_settle_s


func _choose(state: BikeState, pedaling: bool, sprinting: bool, grade: float) -> String:
	if feet_down:
		return "hoods_cruise"
	if sprinting and pedaling:
		return "sprint_standing"
	if pedaling and grade > _t.stand_grade:
		return "out_of_saddle_climb"
	return RiderFit.choose_pose(_t, state.speed, sprinting, pedaling, grade, state.lean)


func _effort_target(pedaling: bool, sprinting: bool, grade: float) -> float:
	if not pedaling:
		return COAST_EFFORT
	if sprinting:
		return 1.0
	return clampf(RIDE_EFFORT + grade * CLIMB_EFFORT_PER_GRADE, RIDE_EFFORT, 1.0)


func _normalized_weights() -> Dictionary:
	var total := 0.0
	for name in _weights:
		total += maxf(_weights[name].value, 0.0)
	var out := {}
	for name in _weights:
		out[name] = maxf(_weights[name].value, 0.0) / maxf(total, 0.0001)
	return out


# --- torso and head ----------------------------------------------------------------------------

func _solve_torso(out: Dictionary, hip: Vector3, wrists: Dictionary, flex: float, head_pitch: float) -> void:
	var reach := sqrt(upper_arm * upper_arm + forearm * forearm + 2.0 * upper_arm * forearm * cos(flex))
	var gap := func(p: float) -> float:  # how far the farther hand is out of reach at pitch p
		var chain := _chain(hip, p, 0.0, 0.0)
		return maxf(chain.shoulder_l.distance_to(wrists.l), chain.shoulder_r.distance_to(wrists.r)) - reach
	var lo := PITCH_RANGE.x
	var hi := PITCH_RANGE.y
	var closest := hi
	for i in PITCH_BRACKETS + 1:  # bracket the most upright pitch that reaches (or the nearest miss)
		var p := lerpf(PITCH_RANGE.x, PITCH_RANGE.y, float(i) / PITCH_BRACKETS)
		if gap.call(p) <= 0.0:
			lo = maxf(p - (PITCH_RANGE.y - PITCH_RANGE.x) / PITCH_BRACKETS, PITCH_RANGE.x)
			hi = p
			break
		if gap.call(p) < gap.call(closest):
			closest = p
	if gap.call(hi) > 0.0:
		lo = closest
		hi = closest
	for i in PITCH_STEPS:  # bisection inside the bracket
		var mid := (lo + hi) * 0.5
		if gap.call(mid) > 0.0:
			lo = mid
		else:
			hi = mid
	var pitch := (lo + hi) * 0.5
	var breath := deg_to_rad(lerpf(_t.breath_easy_deg, _t.breath_hard_deg, _effort.value)) * sin(_breath_phase)
	var chain := _chain(hip, pitch, _shift.value, breath)
	var bones: Dictionary = chain.bones
	var look: Vector2 = _look.value
	var shares := LookAround.head_shares(_t)
	bones.spine_03 = _yaw(look.x * shares.spine) * (bones.spine_03 as Basis)
	bones.neck_01 = _yaw(look.x * (shares.spine + shares.neck)) * _roll(_shift.value) * _pitch(lerpf(pitch, head_pitch, NECK_SHARE) - look.y * _t.head_look_pitch_neck_share)
	bones.Head = _yaw(_head_yaw.value + look.x) * _roll(_head_roll.value) * _pitch(head_pitch - look.y)
	out.bones = bones
	for key in ["pelvis", "hip_l", "hip_r", "shoulder_l", "shoulder_r"]:
		out[key] = chain[key]


## Forward kinematics of the trunk: the pelvis placed so the hip joints land on hip, the trunk
## pitched forward by pitch (shared down the spine), rolled to the inside by shift.
func _chain(hip: Vector3, pitch: float, shift: float, breath: float) -> Dictionary:
	var r := _rest
	var deltas: Array[Basis] = []
	var shares := [_t.spine_pelvis_share, _t.spine_lower_share, _t.spine_mid_share, _t.spine_upper_share]
	var scale_to_curl: float = SPINE_CURL / (shares[0] + shares[1] + shares[2] + shares[3])
	var share := 0.0
	for i in SPINE.size():
		share += shares[i] * scale_to_curl
		deltas.append(_roll(shift * share) * _pitch(pitch * share))
	deltas[3] = deltas[3] * _pitch(-breath)
	var hip_mid: Vector3 = (r.thigh_l + r.thigh_r) * 0.5
	var pelvis: Vector3 = hip - deltas[0] * (hip_mid - r.pelvis)
	var joint := pelvis
	for i in range(1, SPINE.size()):
		joint += deltas[i - 1] * (r[SPINE[i]] - r[SPINE[i - 1]])
	var chest: Vector3 = joint
	var out := {"pelvis": pelvis, "bones": {}}
	for i in SPINE.size():
		out.bones[SPINE[i]] = deltas[i]
	for side in SIDES:
		out["hip_" + side] = pelvis + deltas[0] * (r["thigh_" + side] - r.pelvis)
		var clav: Basis = deltas[3] * _yaw(-SIDES[side] * deg_to_rad(_t.shoulder_protract_deg)) * _roll(SIDES[side] * deg_to_rad(_t.shoulder_drop_deg))
		var clav_pos: Vector3 = chest + deltas[3] * (r["clavicle_" + side] - r.spine_03)
		out.bones["clavicle_" + side] = clav
		out["shoulder_" + side] = clav_pos + clav * (r["upperarm_" + side] - r["clavicle_" + side])
	return out


# --- legs and arms -----------------------------------------------------------------------------

func _solve_leg(out: Dictionary, side: String, pedal: Transform3D, ground: Vector3) -> void:
	var s: float = SIDES[side]
	var foot_on_pedal := pedal.basis * _pitch(deg_to_rad(toe_down_deg(side)))  # the pedal turns with the clipped-in foot
	var on_pedal := _ankle_on_pedal(side, pedal.origin, foot_on_pedal)
	var foot_on_ground := _yaw(s * TOE_OUT)
	var wd: float = _down[side].value
	var arc := sin(PI * clampf(wd, 0.0, 1.0))
	var ankle := on_pedal.lerp(ground, wd) + Vector3(s * FOOT_ARC.x, FOOT_ARC.y, 0.0) * arc
	var foot := Basis(Quaternion(foot_on_pedal).slerp(Quaternion(foot_on_ground), clampf(wd, 0.0, 1.0)))
	var hip: Vector3 = out["hip_" + side]
	var forward := pedal.basis * Vector3.FORWARD
	var open: float = _knee_out[side].value + STRADDLE_KNEE_OUT * wd - TUCK_KNEE_IN * _tuck
	out["ankle_" + side] = ankle
	out["foot_" + side] = foot
	out["knee_pole_" + side] = (hip + ankle) * 0.5 + (forward * cos(open) + Vector3(s, 0.0, 0.0) * sin(open)) * POLE_DIST


## The ankle of a foot clipped into the pedal at spindle, the foot (and pedal) turned to foot.
func _ankle_on_pedal(side: String, spindle: Vector3, foot: Basis) -> Vector3:
	var sole_to_ball: float = _rest["ball_" + side].y - _rest.shoe_sole.y
	var ball := spindle + foot * Vector3(0.0, RiderFit.SOLE_ABOVE_SPINDLE_M + sole_to_ball, RiderFit.BALL_BEHIND_SPINDLE_M)
	return ball - foot * (_rest["ball_" + side] - _rest["foot_" + side])


## How far a foot's toe points down (degrees) at the current crank angle: most just past the
## bottom, heel a little down at 3 o'clock. The bike tilts the pedal by the same angle.
func toe_down_deg(side: String) -> float:
	var a := _crank if SIDES[side] > 0.0 else _crank + PI
	return rad_to_deg(_fit.toe_down_mean + _fit.toe_down_amplitude * cos(a)) + _t.ankle_skew_deg * sin(a)


## The hand's rotation from rest that points it along dirs[0] with its palm toward dirs[1].
func _hand_turn(side: String, dirs: Array) -> Basis:
	return _frame(dirs[0], dirs[1]) * _frame(_rest_hand_dir(side), _rest_palm(side)).inverse()


func _rest_hand_dir(side: String) -> Vector3:
	return (_rest["hand_" + side] - _rest["lowerarm_" + side]).normalized()


func _rest_palm(side: String) -> Vector3:
	var across: Vector3 = _rest["pinky_01_" + side] - _rest["index_01_" + side]
	return _rest_hand_dir(side).cross(across).normalized() * float(SIDES[side])


func _solve_arm(out: Dictionary, side: String, wrist: Vector3) -> void:
	var s: float = SIDES[side]
	var shoulder: Vector3 = out["shoulder_" + side]
	out["wrist_" + side] = wrist
	var out_share: float = _t.elbow_out * (1.0 - TUCK_ELBOW_IN * _tuck)
	var bend := Vector3(s * out_share, -(1.0 - out_share), 0.3).normalized()
	out["elbow_pole_" + side] = (shoulder + wrist) * 0.5 + bend * POLE_DIST


func _ground_ankle(upright: Transform3D, side: String) -> Vector3:
	var s: float = SIDES[side]
	var p := Vector3(s * _t.stop_foot_out_m, ankle_height, upright.origin.z - STOP_FOOT_AHEAD_M)
	var walk: float = _down.r.value
	var phase := _walk_phase + (0.0 if s < 0.0 else PI)
	p.z += walk * _t.walk_stride_m * 0.5 * sin(phase)
	p.y += walk * _t.walk_step_height_m * maxf(0.0, cos(phase))
	return p


## Out of the saddle: over the bottom bracket (a little ahead), as high as the leg reaching the
## pedal at the bottom of the stroke with the knee at stand_knee_bdc_deg allows, the foot toed down
## on that pedal as the stroke has it there.
func _standing_hip(upright: Transform3D) -> Vector3:
	var spindle := upright.origin + Vector3(SIDES.r * RiderFit.ANKLE_HALF_SPACING, -_fit.crank_length, 0.0)
	var ankle := _ankle_on_pedal("r", spindle, _pitch(_fit.toe_down_mean + _fit.toe_down_amplitude))
	var knee := deg_to_rad(_t.stand_knee_bdc_deg)
	var reach := sqrt(thigh * thigh + shank * shank - 2.0 * thigh * shank * cos(knee))
	var hip := Vector3(upright.origin.x, 0.0, upright.origin.z - _t.stand_hip_ahead_m)
	var flat := Vector2(hip.x + _rest.thigh_r.x - ankle.x, hip.z - ankle.z)
	hip.y = ankle.y + sqrt(maxf(reach * reach - flat.length_squared(), 0.0))
	return hip


## hip lowered, if need be, until both hip joints (the pelvis rolled by the inside shift) are within
## reach of their ankles on the pedals with the knee no straighter than knee_max_deg.
func _within_leg_reach(hip: Vector3, contacts: Dictionary) -> Vector3:
	var limit := sqrt(thigh * thigh + shank * shank - 2.0 * thigh * shank * cos(deg_to_rad(_t.knee_max_deg)))
	var joints := _chain(hip, 0.0, _shift.value, 0.0)
	for side in SIDES:
		var pedal: Transform3D = contacts["pedal_" + side]
		var ankle := _ankle_on_pedal(side, pedal.origin, pedal.basis * _pitch(deg_to_rad(toe_down_deg(side))))
		var joint: Vector3 = joints["hip_" + side]
		var flat := Vector2(joint.x - ankle.x, joint.z - ankle.z)
		var highest := ankle.y + sqrt(maxf(limit * limit - flat.length_squared(), 0.0))
		hip.y -= maxf(joint.y - highest, 0.0)
		joints = _chain(hip, 0.0, _shift.value, 0.0)
	return hip


## The axis a finger joint bends about, for a curl toward its pad: a finger's pad faces the palm; the
## thumb's faces across the palm toward the little finger (and a little toward the palm), so it
## wraps under the hand rather than folding back up the forearm. along is the bone's direction,
## across runs from the index knuckle to the little finger's; a thumb_pad_palm_share (Tuning) makes
## it a thumb.
static func curl_axis(along: Vector3, palm: Vector3, across: Vector3, thumb_pad_palm_share: float = NAN) -> Vector3:
	var thumb := not is_nan(thumb_pad_palm_share)
	var pad := (across.normalized() + palm * thumb_pad_palm_share).normalized() if thumb else palm
	return along.cross(pad).normalized()


## Finger curls for the hands on the grips these weights hold, each eased through the pose springs,
## with the index and middle fingers squeezing the brake blade under braking.
func _fingers(grip_share: Dictionary) -> Dictionary:
	var out := {}
	for finger in FINGERS:
		var c := Vector3.ZERO
		for kind in grip_share:
			c += grip_share[kind] * (FINGER_POSE[kind][finger] as Vector3)
		if finger in BRAKE_FINGERS:
			c += BRAKE_SQUEEZE * _brake.value
		out[finger] = c
	return out


## Astride the top tube in front of the saddle, the standing leg nearly straight.
func _stop_hip(upright: Transform3D, ground: Dictionary) -> Vector3:
	var shift: float = _down.l.value - _down.r.value
	var hip := Vector3(-STOP_HIP_SHIFT_M * shift, 0.0, upright.origin.z + STOP_HIP_AHEAD_M)
	var foot: Vector3 = ground.l
	var joint_x: float = hip.x + _rest.thigh_l.x
	var flat := Vector2(joint_x - foot.x, hip.z - foot.z).length()
	var leg := (thigh + shank) * STOP_LEG_REACH
	hip.y = foot.y + sqrt(maxf(leg * leg - flat * flat, 0.0))
	return hip


# --- small helpers -----------------------------------------------------------------------------

func _fp2(v: Vector2) -> Vector3:
	return RiderFit.fp(Vector3(v.x, v.y, 0.0))


## Forward pitch (the top goes toward -z) by p radians.
static func _pitch(p: float) -> Basis:
	return Basis(Vector3.RIGHT, -p)


## Roll to the right (the top goes toward +x) by r radians.
static func _roll(r: float) -> Basis:
	return Basis(Vector3(0, 0, 1), -r)


## Turn to the right (the front goes toward +x) by y radians.
static func _yaw(y: float) -> Basis:
	return Basis(Vector3.UP, -y)


static func _frame(dir: Vector3, palm: Vector3) -> Basis:
	var x := dir.normalized()
	var y := (palm - x * palm.dot(x)).normalized()
	return Basis(x, y, x.cross(y))
