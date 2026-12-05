class_name RiderRig
extends Node3D
## A mannequin pro road cyclist built from the body numbers in the fit file and posed each tick
## from RiderFit: legs are solved hip to knee to ankle with the foot on the pedal, arms shoulder to
## elbow to the grip, the back is slightly rounded and the head is up. Rig-local space is the
## fit's own (x forward, y up, z right) mapped by fp() into Godot axes, origin at the bottom bracket.

const JERSEY := Color(0.55, 0.012, 0.02)
const BIBS := Color(0.07, 0.07, 0.09)
const SKIN := Color(0.74, 0.53, 0.39)
const SOCK := Color(0.88, 0.88, 0.87)
const SHOE := Color(0.86, 0.86, 0.84)
const HELMET := Color(0.88, 0.89, 0.90)
const GLOVE := Color(0.08, 0.08, 0.09)
const LENSES := Color(0.08, 0.10, 0.12)
const BACK_ROUND_M := 0.03
const SHORTS_FRACTION := 0.62
const SLEEVE_CUT_M := 0.06
const SOCK_HEIGHT_M := 0.18
const KNEE_OUT_TAN := 0.21  # tan of about 12 degrees
const CORNER_BLEND_S := 0.2
## The shoulder cap is a sphere just fuller than the upper arm it caps, so it blends into the sleeve.
const DELT_TO_ARM_RADIUS := 1.06

var fit: RiderFit
var _params: Dictionary
var _corner_w: float = 0.0
var _leg: Array[Dictionary] = []
var _arm: Array[Dictionary] = []
var _pelvis: MeshInstance3D
var _back_low: MeshInstance3D
var _back_high: MeshInstance3D
var _neck: MeshInstance3D
var _head: MeshInstance3D
var _helmet: MeshInstance3D
var _glasses: MeshInstance3D
var _delts: Array[MeshInstance3D] = []


## Fit coordinates (x forward, y up, z right) to Godot rig-local (right = +X, forward = -Z).
static func fp(v: Vector3) -> Vector3:
	return Vector3(v.z, v.y, -v.x)


func _init(fit_: RiderFit) -> void:
	fit = fit_
	_params = fit.pose("hoods_cruise")
	var body: Dictionary = fit.raw.body
	_pelvis = MeshParts.ball(self, Vector3.ZERO, 1.0, BIBS)
	_back_low = MeshParts.limb(self, Vector3.ZERO, Vector3.UP, 0.5, 0.5, JERSEY)
	_back_high = MeshParts.limb(self, Vector3.ZERO, Vector3.UP, 0.5, 0.5, JERSEY)
	_neck = MeshParts.limb(self, Vector3.ZERO, Vector3.UP, fit.diameter("neck") * 0.5, fit.diameter("neck") * 0.46, SKIN)
	_head = MeshParts.ball(self, Vector3.ZERO, 1.0, SKIN)
	_helmet = MeshParts.ball(self, Vector3.ZERO, 1.0, HELMET)
	_glasses = MeshParts.box(self, Vector3.ZERO, Vector3(body.head.sunglasses_width, body.head.sunglasses_lens_height, 0.02), LENSES)
	for i in 2:
		_delts.append(MeshParts.ball(self, Vector3.ZERO, 1.0, JERSEY))
		_leg.append(_make_leg())
		_arm.append(_make_arm())


func _make_leg() -> Dictionary:
	var thigh_r := fit.diameter("thigh_upper") * 0.5
	var mid_r := fit.diameter("thigh_mid") * 0.5
	var knee_r := fit.diameter("knee") * 0.5
	var calf_r := fit.diameter("calf") * 0.5
	var ankle_r := fit.diameter("ankle") * 0.5
	var foot: Dictionary = fit.raw.body.foot
	return {
		"short": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, thigh_r, lerpf(thigh_r, mid_r, SHORTS_FRACTION), BIBS),
		"thigh": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, lerpf(thigh_r, mid_r, SHORTS_FRACTION), knee_r, SKIN),
		"knee": MeshParts.ball(self, Vector3.ZERO, knee_r, SKIN),
		"shin": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, knee_r * 0.95, ankle_r * 1.15, SKIN),
		"calf": MeshParts.ball(self, Vector3.ZERO, calf_r, SKIN, Vector3(1.0, 1.5, 1.0)),
		"sock": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, ankle_r * 1.2, ankle_r * 1.05, SOCK),
		"shoe": MeshParts.ball(self, Vector3.ZERO, 1.0, SHOE),
		"pedal": MeshParts.box(self, Vector3.ZERO, Vector3(fit.raw.bike.drivetrain.pedal_width, 0.018, fit.raw.bike.drivetrain.pedal_length), BIBS),
		"shoe_size": Vector3(foot.shoe_width * 0.5, foot.shoe_heel_height_above_sole * 0.5, foot.shoe_length * 0.5),
	}


func _make_arm() -> Dictionary:
	var arm_r := fit.diameter("upper_arm") * 0.5
	var fore_r := fit.diameter("forearm") * 0.5
	var wrist_r := fit.diameter("wrist") * 0.5
	return {
		"sleeve": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, arm_r, arm_r * 0.92, JERSEY),
		"upper": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, arm_r * 0.92, fore_r, SKIN),
		"elbow": MeshParts.ball(self, Vector3.ZERO, fore_r * 1.05, SKIN),
		"fore": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, fore_r, wrist_r, SKIN),
		"hand": MeshParts.limb(self, Vector3.ZERO, Vector3.UP, 0.032, 0.026, GLOVE),
	}


## pose_name picks the target posture; crank is the right crank angle; steer_basis and head_bottom
## (both rig-local) carry the hands with the bars. dt = 0 snaps the blend.
func pose(pose_name: String, crank: float, lean: float, steer_basis: Basis, head_bottom: Vector3, blend_s: float, dt: float) -> void:
	var target := fit.pose(pose_name)
	_params = target if dt == 0.0 else RiderFit.blend(_params, target, 1.0 - exp(-dt / maxf(blend_s, 0.01)))
	var corner := 1.0 if pose_name == "coast_corner" else 0.0
	_corner_w = corner if dt == 0.0 else move_toward(_corner_w, corner, dt / CORNER_BLEND_S)
	var hip := _params.hip as Vector2
	var shoulder_xy := fit.shoulder_xy(_params)
	var hip_c := Vector3(hip.x, hip.y, 0.0)
	var shoulder_c := Vector3(shoulder_xy.x, shoulder_xy.y, 0.0)
	_pose_torso_and_head(hip_c, shoulder_c)
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var inside := 1.0 if (lean * side) > 0.0 else 0.0
		_pose_leg(i, side, crank, hip, KNEE_OUT_TAN * _corner_w * inside)
		_pose_arm(i, side, steer_basis, head_bottom)


func _pose_torso_and_head(hip_c: Vector3, shoulder_c: Vector3) -> void:
	var body: Dictionary = fit.raw.body
	var up := (shoulder_c - hip_c)
	var mid := (hip_c + shoulder_c) * 0.5 + Vector3(-up.y, up.x, 0.0).normalized() * BACK_ROUND_M  # bows the back up
	var waist: Dictionary = body.girths_diameters.waist
	var chest: Dictionary = body.girths_diameters.chest
	var pelvis: Dictionary = body.girths_diameters.pelvis
	_pelvis.transform = Transform3D(Basis.from_scale(Vector3(pelvis.width * 0.5, pelvis.depth * 0.5, pelvis.depth * 0.5)), fp(hip_c))
	MeshParts.place_oval(_back_low, fp(hip_c), fp(mid), waist.depth, waist.width)
	MeshParts.place_oval(_back_high, fp(mid), fp(shoulder_c), chest.depth, chest.width)
	var neck_angle := deg_to_rad(_params.torso_deg + _params.neck_ext_deg)
	var neck_top := shoulder_c + Vector3(cos(neck_angle), sin(neck_angle), 0.0) * fit.neck
	MeshParts.place(_neck, fp(shoulder_c), fp(neck_top))
	var head: Dictionary = body.head
	var head_c := neck_top + Vector3(0.02, 0.07, 0.0)
	var hd: Dictionary = body.segment_lengths
	_head.transform = Transform3D(Basis.from_scale(Vector3(hd.head_width * 0.5, hd.head_height * 0.5, hd.head_depth * 0.5)), fp(head_c))
	var shell_c := head_c + Vector3(-0.025, head.helmet_shell_above_head - 0.005, 0.0)
	_helmet.transform = Transform3D(Basis.from_scale(Vector3(head.helmet_width * 0.5, head.helmet_height * 0.55, head.helmet_aero_length * 0.5)), fp(shell_c))
	_glasses.position = fp(head_c + Vector3(hd.head_depth * 0.5 - 0.005, 0.02, 0.0))
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		_delts[i].transform = Transform3D(Basis.from_scale(Vector3.ONE * fit.diameter("upper_arm") * 0.5 * DELT_TO_ARM_RADIUS), fp(shoulder_c + Vector3(0, -0.01, side * RiderFit.SHOULDER_HALF_SPACING)))


func _pose_leg(i: int, side: float, crank: float, hip: Vector2, knee_out: float) -> void:
	var l: Dictionary = _leg[i]
	var hip3 := Vector3(hip.x, hip.y, side * RiderFit.HIP_HALF_SPACING)
	var solved := fit.solve_leg(hip3, crank, side, knee_out)
	var hip_p := fp(hip3)
	var knee_p := fp(solved.knee)
	var ankle_p := fp(solved.ankle)
	var split := hip_p.lerp(knee_p, SHORTS_FRACTION)
	MeshParts.place(l.short, hip_p, split)
	MeshParts.place(l.thigh, split, knee_p)
	(l.knee as Node3D).position = knee_p
	var sock_top := ankle_p + (knee_p - ankle_p).normalized() * SOCK_HEIGHT_M
	MeshParts.place(l.shin, knee_p, sock_top)
	MeshParts.place(l.sock, sock_top, ankle_p)
	(l.calf as Node3D).position = knee_p.lerp(ankle_p, 0.3) + Vector3(0.0, 0.0, 0.03)
	var rot := Basis(Vector3.RIGHT, -solved.foot_toe_down)
	var along := Vector3(cos(solved.foot_toe_down), -sin(solved.foot_toe_down), 0.0)
	var ball := solved.ball as Vector3
	var shoe_center := ball - along * 0.0575 + Vector3(sin(solved.foot_toe_down), cos(solved.foot_toe_down), 0.0) * 0.032
	(l.shoe as Node3D).transform = Transform3D(rot * Basis.from_scale(l.shoe_size), fp(shoe_center))
	(l.pedal as Node3D).transform = Transform3D(rot, fp(solved.spindle))


func _pose_arm(i: int, side: float, steer_basis: Basis, head_bottom: Vector3) -> void:
	var a: Dictionary = _arm[i]
	var solved := fit.solve_arm_for_pose(_params, side)
	var shoulder := fp(solved.shoulder)
	var wrist := _steered(fp(solved.wrist), steer_basis, head_bottom)
	var grip_xy := _params.grip as Vector2
	var grip := _steered(fp(Vector3(grip_xy.x, grip_xy.y, side * _params.hand_half_width)), steer_basis, head_bottom)
	var elbow := fp(RiderFit.solve_joint(solved.shoulder, solved.wrist, fit.upper_arm, fit.forearm,
			Vector3(_params.elbow_hint.x, _params.elbow_hint.y, side * RiderFit.ELBOW_OUT)).mid)
	if wrist.distance_to(shoulder) > fit.upper_arm + fit.forearm - 0.001:
		elbow = RiderFit.solve_joint(shoulder, wrist, fit.upper_arm, fit.forearm, Vector3(0, -1, 0)).mid
	var sleeve_end := shoulder.lerp(elbow, 1.0 - SLEEVE_CUT_M / fit.upper_arm)
	MeshParts.place(a.sleeve, shoulder, sleeve_end)
	MeshParts.place(a.upper, sleeve_end, elbow)
	(a.elbow as Node3D).position = elbow
	MeshParts.place(a.fore, elbow, wrist)
	MeshParts.place(a.hand, wrist, wrist.lerp(grip, 1.0) + (grip - wrist).normalized() * 0.01)


static func _steered(p: Vector3, steer_basis: Basis, head_bottom: Vector3) -> Vector3:
	return steer_basis * (p - head_bottom) + head_bottom
