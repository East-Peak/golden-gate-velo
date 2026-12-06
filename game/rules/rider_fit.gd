class_name RiderFit
extends RefCounted
## The bike and rider geometry from data/rider/fit.json, plus the pure math that poses a rider on
## it: pose parameters, blending, two-link limb solving, foot pitch through the pedal stroke, and
## which pose the rider should be in. Coordinates match the file: x forward, y up, z to the rider's
## right, meters, bottom bracket at the origin. No nodes here, so it is all unit-testable.

const DEFAULT_PATH := "res://data/rider/fit.json"
const POSES := ["hoods_cruise", "drops", "climb_seated_tops", "aero_tuck", "coast_corner"]
const HIP_HALF_SPACING := 0.085
const ANKLE_HALF_SPACING := 0.09
const SHOULDER_HALF_SPACING := 0.19
const BALL_TO_ANKLE_M := 0.15  # horizontal distance along the foot from ball of foot to ankle joint
const BALL_BEHIND_SPINDLE_M := 0.005
const SOLE_ABOVE_SPINDLE_M := 0.012
const SHOE_STACK_M := 0.02  # sole, cleat and insole under the foot, below the ankle's measured height
const LEVEL_CRANK := 1.5 * PI  # right pedal forward, cranks at 3 and 9 o'clock
const HAND_HALF_WIDTH := {"hood": 0.19, "drop": 0.205, "tops": 0.17, "tuck": 0.09}
const ELBOW_OUT := 0.12

var raw: Dictionary
var variant: String
var thigh: float
var shank: float
var upper_arm: float
var forearm: float
var hand: float
var trunk: float
var neck: float
var ankle_height: float
var crank_length: float
var toe_down_mean: float  # radians
var toe_down_amplitude: float
var _girth_scale: Dictionary
var _variant: Dictionary


static func load_default(variant_name: String = "road_racer") -> RiderFit:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_PATH))
	return from_dict(parsed, variant_name) if parsed is Dictionary else null


static func from_dict(d: Dictionary, variant_name: String = "road_racer") -> RiderFit:
	var variants: Dictionary = d.get("body_variants", {})
	if not variants.has(variant_name) or not variants[variant_name] is Dictionary:
		return null
	var f := RiderFit.new()
	f.raw = d
	f.variant = variant_name
	f._variant = variants[variant_name]
	f._girth_scale = f._variant.get("girth_scale", {})
	var k: float = f._variant.get("segment_length_scale", 1.0)
	var seg: Dictionary = d.body.segment_lengths
	f.thigh = seg.thigh * k
	f.shank = seg.shank_knee_to_ankle * k
	f.upper_arm = seg.upper_arm * k
	f.forearm = seg.forearm_elbow_to_wrist * k
	f.hand = seg.hand_wrist_to_palm_center * k
	f.trunk = seg.trunk_hip_to_shoulder_joint * k
	f.neck = seg.neck * k
	f.ankle_height = seg.ankle_height * k
	f.crank_length = d.bike.drivetrain.crank_length
	var ank: Dictionary = d.motion.ankling
	f.toe_down_mean = deg_to_rad((ank.bdc_foot_toe_down_deg + ank.tdc_foot_toe_down_deg) * 0.5)
	f.toe_down_amplitude = deg_to_rad((ank.bdc_foot_toe_down_deg - ank.tdc_foot_toe_down_deg) * 0.5)
	return f


func joint(name: String) -> Vector2:
	var a: Array = raw.bike.joints_xy[name]
	return Vector2(a[0], a[1])


func contact(name: String) -> Vector2:
	var a: Array = raw.fit.contact_xy[name]
	return Vector2(a[0], a[1])


## Round-capsule diameter in meters for a body part (see girths_diameters), with the variant's scale.
func diameter(part: String) -> float:
	var g: Dictionary = raw.body.girths_diameters
	var base: float = g[part].get("diameter", g[part].get("width", 0.1))
	var scale := 1.0
	for key in [part, part.split("_")[0], "default"]:
		if _girth_scale.has(key):
			scale = _girth_scale[key]
			break
	return base * scale


## Fit coordinates (x forward, y up, z right) to Godot rig-local (right = +X, forward = -Z).
static func fp(v: Vector3) -> Vector3:
	return Vector3(v.z, v.y, -v.x)


## Which part of the bars a pose holds: hood, drop or tops ("tuck" is the tops by the stem).
func grip_kind(name: String) -> String:
	if name == "aero_tuck":
		return "tuck"
	for kind in ["drop", "tops", "hood"]:
		if String(raw.poses[name].grip).begins_with(kind):
			return kind
	return "hood"


## Pose parameters: {hip, torso_deg, wrist, grip, elbow_hint, neck_ext_deg, hand_half_width, elbow_flexion_deg}.
func pose(name: String) -> Dictionary:
	var p: Dictionary = raw.poses[name]
	var width_key := grip_kind(name)
	var kind := "tops" if width_key == "tuck" else width_key
	var grip_key: String = {"hood": "hood_grip", "drop": "drop_grip", "tops": "tops_grip"}[kind]
	var wrist := _v2(p.wrist_xy)
	var shoulder := _v2(p.shoulder_xy)
	var elbow := _v2(p.elbow_xy)
	var neck_ext := 25.0
	var m := RegEx.create_from_string("(\\d+) deg").search(String(p.head_neck))
	if m:
		neck_ext = float(m.get_string(1))
	return {
		"hip": _v2(p.hip_xy), "torso_deg": p.torso_deg_from_horizontal, "wrist": wrist,
		"grip": contact(grip_key), "elbow_hint": elbow - (shoulder + wrist) * 0.5,
		"neck_ext_deg": neck_ext, "hand_half_width": HAND_HALF_WIDTH[width_key],
		"elbow_flexion_deg": float(p.elbow_flexion_deg),
	}


static func blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := {}
	for key in a:
		out[key] = lerpf(a[key], b[key], t) if a[key] is float else a[key].lerp(b[key], t)
	return out


func shoulder_xy(p: Dictionary) -> Vector2:
	var a := deg_to_rad(p.torso_deg)
	return p.hip + Vector2(cos(a), sin(a)) * trunk


## The pose a rider takes given what they are doing.
static func choose_pose(t: Tuning, speed: float, sprinting: bool, pedaling: bool, grade: float, lean: float) -> String:
	if sprinting:
		return "drops"
	if not pedaling and absf(rad_to_deg(lean)) > t.corner_pose_lean_deg:
		return "coast_corner"
	if not pedaling and speed * 3.6 > t.tuck_speed_kmh:
		return "aero_tuck"
	if grade > t.climb_pose_grade:
		return "climb_seated_tops"
	return "hoods_cruise"


## Where the right crank rests while coasting in a pose; otherwise it stays where it is.
static func coast_crank(pose_name: String, lean: float, current: float) -> float:
	match pose_name:
		"coast_corner":
			return PI if lean > 0.0 else 0.0  # outside pedal down
		"aero_tuck":
			return LEVEL_CRANK
	return current


## Leg for one side: {knee, ankle, ball, spindle (Vector3), foot_toe_down (radians), reach_error}.
func solve_leg(hip: Vector3, crank: float, side: float, knee_out: float = 0.0) -> Dictionary:
	var a := crank if side > 0.0 else crank + PI
	var spindle := Vector3(-crank_length * sin(a), -crank_length * cos(a), side * ANKLE_HALF_SPACING)
	var toe_down := toe_down_mean + toe_down_amplitude * cos(a)
	var along := Vector3(cos(toe_down), -sin(toe_down), 0.0)
	var up := Vector3(sin(toe_down), cos(toe_down), 0.0)
	var ball := spindle + Vector3(-BALL_BEHIND_SPINDLE_M, SOLE_ABOVE_SPINDLE_M, 0.0)
	var ankle := ball - along * BALL_TO_ANKLE_M + up * (ankle_height + SHOE_STACK_M)
	var bend := Vector3(1.0, 0.1, side * knee_out)
	var j := solve_joint(hip, ankle, thigh, shank, bend)
	return {"knee": j.mid, "ankle": ankle, "ball": ball, "spindle": spindle, "foot_toe_down": toe_down, "reach_error": j.error}


## Arm for one side in a pose: {shoulder, elbow, wrist, reach_error, elbow_flexion_deg}.
func solve_arm_for_pose(p: Dictionary, side: float) -> Dictionary:
	var s := shoulder_xy(p)
	var shoulder := Vector3(s.x, s.y, side * SHOULDER_HALF_SPACING)
	var wrist := Vector3(p.wrist.x, p.wrist.y, side * p.hand_half_width)
	var bend := Vector3(p.elbow_hint.x, p.elbow_hint.y, side * ELBOW_OUT)
	var j := solve_joint(shoulder, wrist, upper_arm, forearm, bend)
	var interior := rad_to_deg((shoulder - j.mid).angle_to(wrist - j.mid))
	return {"shoulder": shoulder, "elbow": j.mid, "wrist": wrist, "reach_error": j.error, "elbow_flexion_deg": 180.0 - interior}


## Middle joint of a two-segment limb from a to b, bending toward bend_dir. error is how far b
## is out of reach (0 when reachable); the joint is placed as if b were at full stretch.
static func solve_joint(a: Vector3, b: Vector3, l1: float, l2: float, bend_dir: Vector3) -> Dictionary:
	var to_b := b - a
	var raw_d := to_b.length()
	var d := clampf(raw_d, absf(l1 - l2) + 0.001, l1 + l2 - 0.0001)
	var axis := to_b.normalized()
	var along := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var height := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var perp := (bend_dir - axis * bend_dir.dot(axis)).normalized()
	return {"mid": a + axis * along + perp * height, "error": maxf(0.0, raw_d - (l1 + l2))}


static func _v2(a: Array) -> Vector2:
	return Vector2(a[0], a[1])
