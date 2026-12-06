extends GutTest
## RiderBody against the real character's rest skeleton (Quaternius Universal Base Characters,
## measured from game/rider/assets/rider.glb and turned to face -Z) on the fit file's bike.

const DT := 1.0 / 60.0
const BB_Y := 0.268

var fit: RiderFit
var t: Tuning
var body: RiderBody


func before_each() -> void:
	fit = RiderFit.load_default()
	t = Tuning.new()
	body = RiderBody.new(fit, t, rest())


## Rest joint positions in rig space (x right, y up, -z forward), unscaled.
static func rest() -> Dictionary:
	var left := {
		"thigh": Vector3(-0.0906, 0.9712, 0.036), "calf": Vector3(-0.0906, 0.5424, 0.0361),
		"foot": Vector3(-0.0906, 0.0865, 0.0875), "ball": Vector3(-0.0906, 0.0152, -0.0547),
		"clavicle": Vector3(-0.031, 1.495, -0.033), "upperarm": Vector3(-0.1919, 1.4555, 0.0654),
		"lowerarm": Vector3(-0.5149, 1.4555, 0.0752), "hand": Vector3(-0.7757, 1.4555, 0.0669),
		"index_01": Vector3(-0.8677, 1.4480, 0.0409), "pinky_01": Vector3(-0.8517, 1.4483, 0.1009),
	}
	var r := {
		"pelvis": Vector3(0, 0.9491, 0.043), "spine_01": Vector3(0, 1.072, 0.0069),
		"spine_02": Vector3(0, 1.178, -0.004), "spine_03": Vector3(0, 1.3109, -0.0069),
		"neck_01": Vector3(0, 1.52, 0.041), "Head": Vector3(0, 1.5998, 0.0174),
		"shoe_sole": Vector3(0, -0.0138, 0),
	}
	for name in left:
		r[name + "_l"] = left[name]
		r[name + "_r"] = left[name] * Vector3(-1, 1, 1)
	return r


## Contact points of the fit's bike, as BikeVisual reports them: the bottom bracket at (0, BB_Y, 0),
## the bars turned by bar radians about the head tube (positive is a right turn), the bike rolled by rock radians about the ground.
func contacts(crank: float, bar: float = 0.0, rock: float = 0.0) -> Dictionary:
	var roll := Basis(Vector3(0, 0, 1), -rock)
	var bb := Vector3(0, BB_Y, 0)
	var at := func(fit_xyz: Vector3) -> Vector3: return roll * (bb + RiderFit.fp(fit_xyz))
	var head_bottom := RiderFit.fp(Vector3(0.4241, 0.413, 0)) + bb
	var head_axis := (RiderFit.fp(Vector3(0.384, 0.544, 0)) + bb - head_bottom).normalized()
	var steer := Basis(head_axis, -bar)
	var c := {
		"saddle": Transform3D(roll, at.call(Vector3(fit.contact("saddle_sit").x, fit.contact("saddle_sit").y, 0))),
		"upright": Transform3D(Basis(), bb),
	}
	for side in [-1.0, 1.0]:
		var key := "r" if side > 0.0 else "l"
		var a := crank if side > 0.0 else crank + PI
		var spindle := Vector3(-fit.crank_length * sin(a), -fit.crank_length * cos(a), side * RiderFit.ANKLE_HALF_SPACING)
		c["pedal_" + key] = Transform3D(roll, at.call(spindle))
		for kind in RiderBody.GRIP_KINDS:
			var g := fit.contact({"hood": "hood_grip", "drop": "drop_grip", "tops": "tops_grip", "tuck": "tops_grip"}[kind])
			var p := bb + RiderFit.fp(Vector3(g.x, g.y, side * RiderFit.HAND_HALF_WIDTH[kind]))
			c["grip_%s_%s" % [kind, key]] = Transform3D(roll * steer, roll * (steer * (p - head_bottom) + head_bottom))
	return c


func state(speed: float, lean: float = 0.0, yaw_rate: float = 0.0) -> BikeState:
	var s := BikeState.new()
	s.speed = speed
	s.lean = lean
	s.yaw_rate = yaw_rate
	s.feet_down = speed < 0.4  # what BikeModel decides when the rider is not pedaling
	return s


## Runs the body for seconds at a steady input and returns the last solve.
func ride(seconds: float, s: BikeState, pedaling: bool = true, sprinting: bool = false, grade: float = 0.0, crank: float = 0.0, bar: float = 0.0) -> Dictionary:
	var out := {}
	for i in int(seconds / DT):
		var roll := body.advance(s, pedaling, sprinting, grade, crank, DT)
		out = body.solve(contacts(crank, bar, roll))
	return out


func knee_deg(out: Dictionary, side: String) -> float:
	var d: float = (out["hip_" + side] as Vector3).distance_to(out["ankle_" + side])
	var cos_knee := (body.thigh * body.thigh + body.shank * body.shank - d * d) / (2.0 * body.thigh * body.shank)
	return rad_to_deg(acos(clampf(cos_knee, -1.0, 1.0)))


func torso_deg(out: Dictionary) -> float:
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var sh: Vector3 = (out.shoulder_l + out.shoulder_r) * 0.5
	return rad_to_deg(atan2(sh.y - hip.y, hip.z - sh.z))


func test_the_rest_table_is_the_character_asset_skeleton() -> void:
	var rig := RiderRig.new(fit, t)
	var table := rest()
	for key in table:
		assert_almost_eq(rig.body.rest_joint(key), table[key], Vector3.ONE * 0.002, key)
	rig.free()


func test_the_arms_are_the_characters_own_length() -> void:
	var r := rest()
	assert_almost_eq(body.upper_arm, r.upperarm_l.distance_to(r.lowerarm_l) * body.scale, 0.001)
	assert_almost_eq(body.forearm, r.lowerarm_l.distance_to(r.hand_l) * body.scale, 0.001)


func test_the_character_is_scaled_to_the_fit_legs() -> void:
	assert_almost_eq(body.thigh + body.shank, fit.thigh + fit.shank, 0.002)
	assert_between(body.scale, 0.95, 1.05)


func test_hips_sit_on_the_saddle_where_the_fit_puts_them() -> void:
	var out := ride(2.0, state(9.0))
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var want := Vector3(0, BB_Y, 0) + RiderFit.fp(Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, 0))
	assert_almost_eq(hip, want, Vector3.ONE * 0.005)


func test_knee_is_open_but_never_locked_at_the_bottom_of_the_stroke() -> void:
	var out := ride(2.0, state(9.0), true, false, 0.0, 0.0)
	assert_between(knee_deg(out, "r"), 140.0, 150.0, "right pedal at the bottom")
	out = ride(1.0, state(9.0), true, false, 0.0, PI)
	assert_between(knee_deg(out, "l"), 140.0, 150.0, "left pedal at the bottom")


func test_knee_is_not_over_bent_at_the_top_and_every_crank_angle_is_reachable() -> void:
	ride(2.0, state(9.0))
	for i in 24:
		var crank := i * TAU / 24.0
		body.advance(state(9.0), true, false, 0.0, crank, DT)
		var out := body.solve(contacts(crank))
		for side in ["l", "r"]:
			assert_between(knee_deg(out, side), 65.0, 152.0, "crank step %d %s" % [i, side])


func test_toe_points_down_at_the_bottom_and_up_at_the_top() -> void:
	var out := ride(1.0, state(9.0), true, false, 0.0, 0.0)
	var toe_bottom: Vector3 = out.foot_r * Vector3(0, 0, -1)
	var toe_top: Vector3 = out.foot_l * Vector3(0, 0, -1)
	assert_almost_eq(rad_to_deg(asin(-toe_bottom.y)), 15.0, 1.0)
	assert_almost_eq(rad_to_deg(asin(-toe_top.y)), -5.0, 1.0)


func test_ankling_stays_modest_heel_down_at_three_toe_down_at_the_bottom() -> void:
	ride(1.0, state(9.0))
	var lo := INF
	var hi := -INF
	for i in 24:
		var crank := i * TAU / 24.0
		body.advance(state(9.0), true, false, 0.0, crank, DT)
		var out := body.solve(contacts(crank))
		var toe := rad_to_deg(asin(-((out.foot_r as Basis) * Vector3(0, 0, -1)).y))
		lo = minf(lo, toe)
		hi = maxf(hi, toe)
		if i == 18:  # crank at 1.5 pi: the right pedal forward, 3 o'clock
			assert_lt(toe, 0.0, "heel a little down at 3 o'clock")
	assert_between(hi, 15.0, 20.0, "toe down 15 to 20 degrees at most")
	assert_gt(lo, -10.0, "never a big heel drop")


func test_ball_of_the_foot_over_the_spindle_sole_flat_on_the_pedal() -> void:
	ride(1.0, state(9.0))
	var r := rest()
	for i in 12:
		var crank := i * TAU / 12.0
		body.advance(state(9.0), true, false, 0.0, crank, DT)
		var c := contacts(crank)
		var out := body.solve(c)
		for side in ["l", "r"]:
			var foot: Basis = out["foot_" + side]
			var ball: Vector3 = out["ankle_" + side] + foot * ((r["ball_" + side] - r["foot_" + side]) * body.scale)
			var pedal: Transform3D = c["pedal_" + side]
			var tilt := Basis(pedal.basis.x, -deg_to_rad(body.toe_down_deg(side)))
			var local := (tilt * pedal.basis).inverse() * (ball - pedal.origin)
			assert_lt(absf(local.z), 0.012, "step %d %s: ball over the spindle" % [i, side])
			var sole_under_ball: float = local.y - (r["ball_" + side].y - r.shoe_sole.y) * body.scale
			assert_between(sole_under_ball, 0.005, 0.02, "step %d %s: sole on the pedal" % [i, side])
			var up: Vector3 = foot * Vector3.UP
			assert_almost_eq(up.angle_to(tilt * pedal.basis * Vector3.UP), 0.0, 0.02, "step %d %s: flat on a pedal tilted with it" % [i, side])


func test_hands_reach_the_bars_with_bent_elbows() -> void:
	for pose_input in [[9.0, true, false, 0.0], [12.0, false, false, -0.06], [6.0, true, false, 0.07]]:
		var out := ride(2.0, state(pose_input[0]), pose_input[1], pose_input[2], pose_input[3])
		for side in ["l", "r"]:
			var reach: float = (out["shoulder_" + side] as Vector3).distance_to(out["wrist_" + side])
			assert_lt(reach, (body.upper_arm + body.forearm) * 0.995, "%s %s never locked" % [body.pose_name, side])
			assert_gt(reach, (body.upper_arm + body.forearm) * 0.8, "%s %s not crumpled" % [body.pose_name, side])


func test_hands_close_around_the_bar_from_its_outside() -> void:
	var r := rest()
	for pose_input in [[9.0, true, false, 0.0], [12.0, false, false, -0.06], [6.0, true, false, 0.07], [9.0, false, false, 0.0, 0.25]]:
		var s := state(pose_input[0], pose_input[4] if pose_input.size() > 4 else 0.0)
		var out := ride(2.0, s, pose_input[1], pose_input[2], pose_input[3])
		var grip: Vector3 = contacts(0.0)["grip_%s_r" % fit.grip_kind(body.pose_name)].origin
		var turn: Basis = out.hand_r
		var rest_dir: Vector3 = (r.hand_r - r.lowerarm_r).normalized()
		var palm: Vector3 = turn * rest_dir.cross(r.pinky_01_r - r.index_01_r).normalized()
		var knuckles: Vector3 = out.wrist_r + turn * ((r.index_01_r + r.pinky_01_r) * 0.5 - r.hand_r) * body.scale
		assert_gt((grip - knuckles).dot(palm), 0.01, "%s: the bar is on the palm side" % body.pose_name)
		assert_lt(grip.distance_to(knuckles), 0.05, "%s: the bar is in the hand" % body.pose_name)


func elbow_flex_deg(out: Dictionary, side: String) -> float:
	var d: float = (out["shoulder_" + side] as Vector3).distance_to(out["wrist_" + side])
	var a := body.upper_arm
	var b := body.forearm
	return 180.0 - rad_to_deg(acos(clampf((a * a + b * b - d * d) / (2.0 * a * b), -1.0, 1.0)))


## The elbow bend as seen side-on: the two-bone joint in the plane of shoulder, wrist and pole,
## projected onto the bike's plane.
func side_elbow_bend_deg(out: Dictionary, side: String) -> float:
	var sh: Vector3 = out["shoulder_" + side]
	var wr: Vector3 = out["wrist_" + side]
	var a := body.upper_arm
	var b := body.forearm
	var d := sh.distance_to(wr)
	var along := (wr - sh).normalized()
	var to_pole: Vector3 = (out["elbow_pole_" + side] as Vector3) - (sh + wr) * 0.5
	var perp := (to_pole - along * to_pole.dot(along)).normalized()
	var x := (a * a - b * b + d * d) / (2.0 * d)
	var elbow := sh + along * x + perp * sqrt(maxf(a * a - x * x, 0.0))
	var flat := func(v: Vector3) -> Vector2: return Vector2(v.z, v.y)
	var upper: Vector2 = flat.call(elbow) - flat.call(sh)
	var lower: Vector2 = flat.call(wr) - flat.call(elbow)
	return rad_to_deg(absf(upper.angle_to(lower)))


## Trunk angle (hip joint to shoulder joint, above the bike's horizontal) and side-on elbow bend
## measured off side-on photos of road racers (Wikimedia Commons; the photos and the points read off
## them stay outside the repo). Hoods: three racers at race effort; drops: five racers descending;
## standing: seven racers out of the saddle on the Mur de Huy (three women, four men), whose hip
## joints ride from 3 cm behind to 18 cm ahead of the bottom bracket.
## Neck: shoulder joint to ear above the same horizontal.
const PHOTO_HOODS := {"trunk": 34.1, "elbow": 52.0, "neck": 30.6}
const PHOTO_DROPS := {"trunk": 31.7, "elbow": 33.9, "neck": 16.7}
const PHOTO_STANDING := {"trunk": 38.1, "elbow": 49.4, "neck": 25.2}
const PHOTO_STANDING_HIP_AHEAD_M := Vector2(-0.026, 0.178)
const PHOTO_MATCH_DEG := 5.0
const PHOTO_NECK_MATCH_DEG := 8.0
## Points on the character's meshes in rest rig space, read off rider.glb: the ear opening (the
## widest point of the head at ear height, midway between the ears), the helmet's tail, the low
## back corner of its rim and its crown, the back of the jersey collar and the trapezius beside it.
const EAR_REST := Vector3(0, 1.690, 0.029)
const HELMET_TAIL_REST := Vector3(0, 1.6621, 0.1572)
const HELMET_RIM_REST := Vector3(0.07, 1.6825, 0.1326)
const HELMET_TOP_REST := Vector3(0, 1.8319, 0.0070)
const COLLAR_BACK_REST := Vector3(0, 1.500, 0.118)
const TRAPEZIUS_REST := Vector3(0.07, 1.575, 0.075)
const HELMET_CLEARANCE_M := 0.03
## The top of the back as the chase camera sees it: the rearmost points of the body mesh across the
## shoulder blades, read off rider.glb the same way.
const BACK_TOP_REST := [
	Vector3(0.014, 1.386, 0.131), Vector3(0.049, 1.411, 0.1355), Vector3(0.05, 1.4385, 0.137),
	Vector3(0.049, 1.466, 0.134), Vector3(0.048, 1.49, 0.13), Vector3(0.045, 1.512, 0.124),
	Vector3(0.036, 1.542, 0.105), Vector3(0.12, 1.467, 0.123), Vector3(0.17, 1.465, 0.124),
	Vector3(0.12, 1.49, 0.119), Vector3(0.12, 1.511, 0.107),
]
## The bike's own origin (where the chase camera hangs from) sits this far ahead of the bottom
## bracket (game/bike/assets/road_bike.json).
const BIKE_ORIGIN_AHEAD_OF_BB_M := 0.0885
## How far the helmet crown shows above the back from the chase camera: about half the helmet.
const HELMET_SHOWN_DEG := 1.5
const SPINE_CHAIN := ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head"]


## Where a rest point carried by a spine-chain bone lands in a solve.
func carried(out: Dictionary, bone: String, rest_point: Vector3) -> Vector3:
	var r := rest()
	var at: Vector3 = out.pelvis
	var i := 0
	while SPINE_CHAIN[i] != bone:
		at += (out.bones[SPINE_CHAIN[i]] as Basis) * ((r[SPINE_CHAIN[i + 1]] - r[SPINE_CHAIN[i]]) * body.scale)
		i += 1
	return at + (out.bones[bone] as Basis) * ((rest_point - r[bone]) * body.scale)


func neck_deg(out: Dictionary) -> float:
	var sh: Vector3 = (out.shoulder_l + out.shoulder_r) * 0.5
	var ear := carried(out, "Head", EAR_REST)
	return rad_to_deg(atan2(ear.y - sh.y, sh.z - ear.z))


func photo_poses() -> Dictionary:
	return {
		"hoods": [PHOTO_HOODS, ride(3.0, state(9.0))],
		"drops": [PHOTO_DROPS, ride(3.0, state(11.0), false, true)],
		"standing": [PHOTO_STANDING, ride(3.0, state(4.0), true, false, t.stand_grade + 0.01)],
	}


func test_head_carriage_matches_the_photos() -> void:
	var poses := photo_poses()
	for name in poses:
		assert_almost_eq(neck_deg(poses[name][1]), poses[name][0].neck, PHOTO_NECK_MATCH_DEG, name)


## Angle above the chase camera's eye level at which it sees a point, the camera straight behind.
func chase_elevation_deg(p: Vector3) -> float:
	var eye := Vector3(0, t.cam_height_m, t.cam_distance_m - BIKE_ORIGIN_AHEAD_OF_BB_M)
	return rad_to_deg(atan2(p.y - eye.y, eye.z - p.z))


func test_the_helmet_clears_the_back_and_shows_above_it_from_the_chase_camera() -> void:
	var poses := photo_poses()
	for name in poses:
		var out: Dictionary = poses[name][1]
		var tail := carried(out, "Head", HELMET_TAIL_REST)
		assert_gt(tail.distance_to(carried(out, "spine_03", COLLAR_BACK_REST)), HELMET_CLEARANCE_M, name + ": helmet tail clear of the collar")
		var rim := carried(out, "Head", HELMET_RIM_REST)
		assert_gt(rim.distance_to(carried(out, "spine_03", TRAPEZIUS_REST)), HELMET_CLEARANCE_M, name + ": helmet rim clear of the back")
		var back := -90.0
		for p: Vector3 in BACK_TOP_REST:
			back = maxf(back, chase_elevation_deg(carried(out, "spine_03", p)))
		var crown := chase_elevation_deg(carried(out, "Head", HELMET_TOP_REST))
		assert_gt(crown - back, HELMET_SHOWN_DEG, name + ": helmet shows above the back from the chase camera")


## The character's arms come to within 1.5 cm of the fit's (an ordinary 1.78 m man's), so with the
## hands on the bars its shoulders land near where the fit's do; any longer and its arm span would
## pass 1.04 of its height.
func test_the_arms_are_near_the_fit_lengths() -> void:
	assert_almost_eq(body.upper_arm, fit.upper_arm, 0.015, "upper arm")
	assert_almost_eq(body.forearm, fit.forearm, 0.005, "forearm")


func test_race_effort_hoods_match_the_photos() -> void:
	var out := ride(3.0, state(9.0))
	assert_almost_eq(torso_deg(out), PHOTO_HOODS.trunk, PHOTO_MATCH_DEG, "trunk")
	for side in ["l", "r"]:
		assert_almost_eq(side_elbow_bend_deg(out, side), PHOTO_HOODS.elbow, PHOTO_MATCH_DEG, side + " elbow")


func test_drops_match_the_photos() -> void:
	var out := ride(3.0, state(11.0), false, true)
	assert_almost_eq(torso_deg(out), PHOTO_DROPS.trunk, PHOTO_MATCH_DEG, "trunk")
	for side in ["l", "r"]:
		assert_almost_eq(side_elbow_bend_deg(out, side), PHOTO_DROPS.elbow, PHOTO_MATCH_DEG, side + " elbow")


func test_standing_climb_matches_the_photos() -> void:
	var out := ride(3.0, state(4.0), true, false, t.stand_grade + 0.01)
	assert_eq(body.pose_name, "out_of_saddle_climb")
	assert_almost_eq(torso_deg(out), PHOTO_STANDING.trunk, PHOTO_MATCH_DEG, "trunk")
	for side in ["l", "r"]:
		assert_almost_eq(side_elbow_bend_deg(out, side), PHOTO_STANDING.elbow, PHOTO_MATCH_DEG, side + " elbow")
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var ahead: float = (contacts(0.0).upright as Transform3D).origin.z - hip.z
	assert_between(ahead, PHOTO_STANDING_HIP_AHEAD_M.x, PHOTO_STANDING_HIP_AHEAD_M.y, "hips over the bottom bracket as the racers'")


## How far the upper back (the spine_03 joint) bows out above the straight line from the hips to
## the shoulders, in meters: a racer's rounded back rather than a plank.
func back_round_m(out: Dictionary) -> float:
	var r := rest()
	var at: Vector3 = out.pelvis
	for i in 3:
		var bone: String = RiderBody.SPINE[i]
		at += (out.bones[bone] as Basis) * ((r[RiderBody.SPINE[i + 1]] - r[bone]) * body.scale)
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var sh: Vector3 = (out.shoulder_l + out.shoulder_r) * 0.5
	var line := (sh - hip).normalized()
	var up := Vector3(1, 0, 0).cross(line)  # perpendicular to the line in the bike's plane, toward the sky
	return (at - hip).dot(up)


func test_a_rounded_back_on_the_hoods_more_in_the_drops_least_climbing() -> void:
	var hoods := back_round_m(ride(3.0, state(9.0)))
	var drops := back_round_m(ride(3.0, state(11.0), false, true))
	var tops := back_round_m(ride(3.0, state(6.0), true, false, 0.07))
	var stand := back_round_m(ride(3.0, state(4.0), true, false, 0.1))
	assert_gt(hoods, 0.025, "hoods")
	assert_gt(drops, hoods + 0.005, "drops")
	assert_lt(tops, hoods, "tops")
	assert_lt(stand, hoods, "standing")


func test_any_spine_share_setting_still_solves() -> void:
	var names := ["spine_pelvis_share", "spine_lower_share", "spine_mid_share", "spine_upper_share"]
	var corners := [[], names]  # every share at its least, then at its most
	for name in names:  # each share alone at its most, the rest at their least
		corners.append([name])
	var specs := {}
	for spec in t.specs():
		specs[spec.name] = spec
	for high: Array in corners:
		for name in names:
			var spec: Dictionary = specs[name]
			t.set(name, spec.max if name in high else spec.min)
		for pose_input in [[9.0, true, false, 0.0], [11.0, false, true, 0.0], [6.0, true, false, 0.07]]:
			var out := ride(2.0, state(pose_input[0]), pose_input[1], pose_input[2], pose_input[3])
			var label := "%s high %s" % [body.pose_name, high]
			assert_true(is_finite(torso_deg(out)), label + ": a pose")
			var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
			var want := Vector3(0, BB_Y, 0) + RiderFit.fp(Vector3(fit.pose(body.pose_name).hip.x, fit.pose(body.pose_name).hip.y, 0))
			assert_almost_eq(hip, want, Vector3.ONE * 0.005, label + ": hips on the saddle")
			for side in ["l", "r"]:
				var reach: float = (out["shoulder_" + side] as Vector3).distance_to(out["wrist_" + side])
				assert_lt(reach, (body.upper_arm + body.forearm) * 0.995, label + " " + side + ": the hand reaches the bar")


func test_rounding_the_back_moves_no_contact() -> void:
	var out := ride(3.0, state(9.0))
	var c := contacts(0.0)
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var want := Vector3(0, BB_Y, 0) + RiderFit.fp(Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, 0))
	assert_almost_eq(hip, want, Vector3.ONE * 0.001, "hips on the saddle")
	for side in ["l", "r"]:
		var reach: float = (out["shoulder_" + side] as Vector3).distance_to(out["wrist_" + side])
		assert_lt(reach, body.upper_arm + body.forearm, side + ": the hand still reaches the hood")
		assert_lt((out["wrist_" + side] as Vector3).distance_to(c["grip_hood_" + side].origin), 0.12, side + ": the wrist stays at the hood")


## At race effort the photographed racers are nearly as low on the hoods as in the drops; the drops
## still read lower.
func test_drops_lower_than_the_hoods() -> void:
	var hoods := torso_deg(ride(3.0, state(9.0)))
	var drops := torso_deg(ride(3.0, state(11.0), false, true))
	assert_lt(drops, hoods - 3.0)


func test_standing_hips_up_and_forward_over_the_bottom_bracket() -> void:
	var seated := ride(2.0, state(9.0))
	var seated_hip: Vector3 = (seated.hip_l + seated.hip_r) * 0.5
	var c := contacts(0.0)
	for input in [[12.0, true, true, 0.0], [4.0, true, false, 0.1]]:
		var out := ride(3.0, state(input[0]), input[1], input[2], input[3])
		var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
		var ahead: float = (c.upright as Transform3D).origin.z - hip.z
		assert_between(ahead, PHOTO_STANDING_HIP_AHEAD_M.x, PHOTO_STANDING_HIP_AHEAD_M.y, "%s: over the bottom bracket" % body.pose_name)
		# the leg sets the height: the knee opens from the seated 145 degrees at the bottom of the
		# stroke to stand_knee_bdc_deg. The photographed racers' hips go forward far more than up
		# (standing hip joints sit no higher above the bottom bracket than seated ones), so the lift
		# only has to clear the saddle.
		assert_gt(hip.y - seated_hip.y, 0.02, "%s: hips up" % body.pose_name)
		assert_gt((c.saddle as Transform3D).origin.z - hip.z, 0.18, "%s: well forward of the saddle" % body.pose_name)


func test_standing_both_feet_reach_the_pedals_at_any_crank_and_lean() -> void:
	var reach := body.thigh + body.shank
	var limit := sqrt(body.thigh * body.thigh + body.shank * body.shank - 2.0 * body.thigh * body.shank * cos(deg_to_rad(t.knee_max_deg)))
	for input in [[12.0, true, true, 0.0], [4.0, true, false, 0.1]]:
		for lean_deg in [-t.max_lean_deg, -15.0, 0.0, 15.0, t.max_lean_deg]:
			var s := state(input[0], deg_to_rad(lean_deg))
			ride(2.0, s, input[1], input[2], input[3])
			for i in 24:
				var crank := i * TAU / 24.0
				var roll := body.advance(s, input[1], input[2], input[3], crank, DT)
				var out := body.solve(contacts(crank, 0.0, roll))
				for side in ["l", "r"]:
					var d: float = (out["hip_" + side] as Vector3).distance_to(out["ankle_" + side])
					assert_lt(d, reach, "%s lean %.0f crank %d %s: the foot reaches the pedal" % [body.pose_name, lean_deg, i, side])
					assert_lt(d, limit + 0.0005, "%s lean %.0f crank %d %s: the knee short of knee_max_deg" % [body.pose_name, lean_deg, i, side])


func test_standing_the_knee_opens_to_the_tuned_angle_at_the_bottom_of_the_stroke() -> void:
	for input in [[12.0, true, true, 0.0], [4.0, true, false, 0.1]]:
		var out := ride(3.0, state(input[0]), input[1], input[2], input[3], 0.0)
		assert_almost_eq(knee_deg(out, "r"), t.stand_knee_bdc_deg, 2.0, "%s: right pedal at the bottom" % body.pose_name)


func test_stopped_hands_still_reach_the_hoods() -> void:
	ride(1.0, state(5.0))
	var out := ride(3.0, state(0.0), false, false, 0.0, RiderBody.READY_CRANK)
	for side in ["l", "r"]:
		assert_lt(elbow_flex_deg(out, side), 60.0, side + " not crumpled")
		assert_gt(elbow_flex_deg(out, side), 8.0, side + " arms not locked")


func test_a_racer_back_flatter_in_the_drops_and_flattest_in_a_tuck() -> void:
	var hoods := torso_deg(ride(3.0, state(9.0)))
	var tops := torso_deg(ride(3.0, state(6.0), true, false, 0.07))
	var tuck := torso_deg(ride(3.0, state(16.0), false, false, -0.06))
	assert_between(hoods, 28.0, 48.0, "hoods")
	assert_gt(tops, hoods, "seated climbing sits up")
	assert_lt(tuck, hoods - 5.0, "tuck is low")


func test_pose_choice_stands_for_sprints_and_steep_climbs() -> void:
	ride(0.1, state(12.0), true, true)
	assert_eq(body.pose_name, "sprint_standing")
	ride(0.1, state(4.0), true, false, t.stand_grade + 0.01)
	assert_eq(body.pose_name, "out_of_saddle_climb")
	ride(0.1, state(9.0))
	assert_eq(body.pose_name, "hoods_cruise")


func test_pose_changes_ease_in_and_never_snap() -> void:
	var a := ride(2.0, state(9.0))
	var b := ride(DT, state(12.0), true, true)
	var hip_a: Vector3 = (a.hip_l + a.hip_r) * 0.5
	var hip_b: Vector3 = (b.hip_l + b.hip_r) * 0.5
	assert_lt(hip_a.distance_to(hip_b), 0.01, "one frame into a sprint the hips have barely moved")
	var c := ride(2.0, state(12.0), true, true)
	assert_gt(hip_a.distance_to((c.hip_l + c.hip_r) * 0.5), 0.1, "and later they are out of the saddle")


func test_bike_rocks_under_a_standing_rider_in_time_with_the_stroke() -> void:
	assert_almost_eq(RiderBody.rock_angle(0.0, 0.2), 0.0, 0.0001, "pedals vertical: bike upright")
	assert_almost_eq(RiderBody.rock_angle(1.5 * PI, 0.2), -0.2, 0.0001, "right foot driving: bike leans left")
	assert_almost_eq(RiderBody.rock_angle(0.5 * PI, 0.2), 0.2, 0.0001, "left foot driving: bike leans right")
	ride(3.0, state(12.0), true, true)
	var roll := body.advance(state(12.0), true, true, 0.0, 1.5 * PI, DT)
	assert_almost_eq(roll, -deg_to_rad(t.sprint_rock_deg), 0.01)
	assert_between(rad_to_deg(absf(roll)), 5.0, 8.0, "a visible rock, not a wild one")
	ride(3.0, state(9.0))
	assert_almost_eq(body.advance(state(9.0), true, false, 0.0, 1.5 * PI, DT), 0.0, 0.002, "seated: no rock")


func test_standing_rider_stays_upright_while_the_bike_rocks() -> void:
	var out := ride(3.0, state(12.0), true, true, 0.0, 1.5 * PI)
	var roll := body.advance(state(12.0), true, true, 0.0, 1.5 * PI, DT)
	out = body.solve(contacts(1.5 * PI, 0.0, roll))
	var hip: Vector3 = (out.hip_l + out.hip_r) * 0.5
	var saddle_x: float = contacts(1.5 * PI, 0.0, roll).saddle.origin.x
	assert_lt(absf(hip.x), absf(saddle_x) * 0.5, "hips stay near the middle while the saddle swings out")


func test_inside_knee_comes_out_more_the_harder_the_turn() -> void:
	var opening := func(lean: float, side: String) -> float:
		var out := ride(1.5, state(10.0, lean, lean * 1.5), false)
		var hip: Vector3 = out["hip_" + side]
		var pole: Vector3 = out["knee_pole_" + side]
		return (pole.x - hip.x) * (1.0 if side == "r" else -1.0)
	var upright: float = opening.call(0.0, "r")
	var mild: float = opening.call(0.15, "r")
	var hard: float = opening.call(0.5, "r")
	assert_gt(mild, upright + 0.02, "a little lean opens the inside knee")
	assert_gt(hard, mild + 0.05, "a hard lean opens it much more")
	assert_almost_eq(opening.call(0.5, "l"), opening.call(0.0, "l"), 0.02, "the outside knee stays in")
	assert_gt(opening.call(-0.5, "l"), mild, "turning left opens the left knee")


func test_knee_out_eases_through_a_flick_without_popping() -> void:
	ride(1.5, state(10.0, -0.45, -0.7), false)
	var last := body.solve(contacts(0.0))
	var worst := 0.0
	for i in 90:
		var lean := lerpf(-0.45, 0.45, clampf(i / 20.0, 0.0, 1.0))
		var roll := body.advance(state(10.0, lean, lean * 1.5), false, false, 0.0, 0.0, DT)
		var out := body.solve(contacts(0.0, 0.0, roll))
		for key in ["knee_pole_l", "knee_pole_r", "ankle_l", "wrist_r", "pelvis"]:
			worst = maxf(worst, (out[key] as Vector3).distance_to(last[key]))
		last = out
	assert_lt(worst, 0.03, "no target jumps more than 3 cm in a frame")


func test_head_turns_into_the_corner_and_stays_more_level_than_the_bike() -> void:
	var out := ride(1.5, state(10.0, 0.4, 0.6), false)
	var face: Vector3 = out.bones.Head * Vector3(0, 0, -1)
	assert_gt(face.x, 0.05, "looking right into a right-hand corner")
	var right: Vector3 = out.bones.Head * Vector3.RIGHT
	assert_gt(right.y, 0.1, "head rolls back against the lean, toward level")
	assert_lt(right.y, sin(0.4), "but not past level")


func test_eyes_look_up_the_road_whatever_the_back_does() -> void:
	for pose_input in [[9.0, true, false], [16.0, false, false], [12.0, true, true]]:
		var out := ride(2.0, state(pose_input[0]), pose_input[1], pose_input[2])
		var face: Vector3 = out.bones.Head * Vector3(0, 0, -1)
		var below_deg := rad_to_deg(asin(-face.y))
		assert_between(below_deg, 0.0, 25.0, "%s: eyes up the road" % body.pose_name)


func test_hands_follow_the_bars_as_they_turn() -> void:
	var straight := ride(1.0, state(3.0), true, false, 0.0, 0.0, 0.0)
	var turned := ride(1.0, state(3.0), true, false, 0.0, 0.0, 0.3)
	assert_gt((turned.wrist_r as Vector3).z, (straight.wrist_r as Vector3).z + 0.03, "right hand comes back in a right turn")
	assert_lt((turned.wrist_l as Vector3).z, (straight.wrist_l as Vector3).z - 0.03, "left hand goes forward")


func test_hard_braking_puts_the_weight_back() -> void:
	var cruise := ride(1.0, state(12.0), false)
	var out := {}
	var s := state(12.0)
	for i in 30:
		s.speed -= t.brake_full_decel_ms2 * DT
		body.advance(s, false, false, 0.0, 0.0, DT)
		out = body.solve(contacts(0.0))
	assert_gt((out.pelvis as Vector3).z, (cruise.pelvis as Vector3).z + 0.02, "hips slide back")


func test_tuning_changes_reach_the_live_rider_without_a_jump() -> void:
	ride(2.0, state(9.0))
	var before := ride(DT, state(12.0), true, true)
	var hip_a: Vector3 = (before.hip_l + before.hip_r) * 0.5
	t.body_pose_settle_s = 0.05  # the slider moves mid-change
	var after := ride(DT, state(12.0), true, true)
	var hip_b: Vector3 = (after.hip_l + after.hip_r) * 0.5
	var settled := ride(1.0, state(12.0), true, true)
	var hip_c: Vector3 = (settled.hip_l + settled.hip_r) * 0.5
	var share := hip_c.distance_to(hip_b) / hip_c.distance_to(hip_a)
	# a 0.05 s settle covers about half the way in one tick: the new time took hold at once, and
	# the move started from where the rider was (a fresh spring would snap or restart)
	assert_between(share, 0.25, 0.8, "one tick at the new settle time, from the current pose")


func curl(out: Dictionary, finger: String) -> float:
	var c: Vector3 = out.fingers[finger]
	return c.x + c.y + c.z


func test_hoods_two_fingers_on_the_blade_the_others_and_the_thumb_wrapped() -> void:
	var out := ride(2.0, state(9.0))
	assert_eq(fit.grip_kind(body.pose_name), "hood")
	for f in ["index", "middle"]:
		assert_lt(curl(out, f), curl(out, "ring") - 40.0, f + " lies along the blade")
	assert_almost_eq(curl(out, "ring"), curl(out, "pinky"), 25.0)
	assert_gt(curl(out, "thumb"), 90.0, "thumb wrapped inside the hood")


func test_the_thumb_wraps_across_the_palm_not_back_up_the_forearm() -> void:
	var r := rest()
	var hand_dir: Vector3 = ((r.index_01_l + r.pinky_01_l) * 0.5 - r.hand_l).normalized()
	var across: Vector3 = r.pinky_01_l - r.index_01_l
	var palm := Vector3.DOWN  # the rest pose holds the palms down
	var thumb := Vector3(-0.0289, -0.0214, -0.0165).normalized()  # left thumb_01 to thumb_02 at rest, rig space
	var axis := RiderBody.curl_axis(thumb, palm, across, t.thumb_pad_palm_share)
	var wrapped := thumb.rotated(axis, deg_to_rad(90.0))
	assert_gt(wrapped.dot(hand_dir), 0.0, "the tip still points down the hand")
	assert_gt(wrapped.dot(across.normalized()), 0.3, "it has crossed toward the little finger")
	var index := hand_dir
	assert_gt(index.rotated(RiderBody.curl_axis(index, palm, across), deg_to_rad(90.0)).dot(palm), 0.99, "a finger curls toward the palm")
	var flat := thumb.rotated(RiderBody.curl_axis(thumb, palm, across, 0.0), deg_to_rad(90.0))
	assert_lt(absf(flat.dot(thumb.cross(across).normalized())), 0.001, "with no share toward the palm the thumb sweeps flat across it")


func test_drops_two_fingers_reach_the_blade_from_the_hook() -> void:
	var out := ride(3.0, state(9.0, 0.25), false)
	assert_eq(fit.grip_kind(body.pose_name), "drop")
	for f in ["index", "middle"]:
		assert_lt(curl(out, f), curl(out, "ring") - 30.0, f + " reaches forward to the blade")
	assert_gt(curl(out, "ring"), 140.0, "ring and little finger wrapped round the hook")


func test_tops_an_even_relaxed_wrap() -> void:
	var out := ride(3.0, state(6.0), true, false, 0.07)
	assert_eq(fit.grip_kind(body.pose_name), "tops")
	for f in ["index", "middle", "ring", "pinky"]:
		assert_between(curl(out, f), 130.0, 175.0, f)


func test_finger_pose_eases_between_grips() -> void:
	var hoods := ride(2.0, state(9.0))
	var next := ride(DT, state(9.0, 0.25), false)
	var drops := ride(3.0, state(9.0, 0.25), false)
	var moved := absf(curl(next, "ring") - curl(hoods, "ring"))
	assert_lt(moved, absf(curl(drops, "ring") - curl(hoods, "ring")) * 0.2 + 0.01, "one tick in, barely changed")


func test_braking_the_two_fingers_squeeze_the_blade() -> void:
	var cruise := ride(1.0, state(12.0), false)
	var out := {}
	var s := state(12.0)
	for i in 30:
		s.speed -= t.brake_full_decel_ms2 * DT
		body.advance(s, false, false, 0.0, 0.0, DT)
		out = body.solve(contacts(0.0))
	for f in ["index", "middle"]:
		assert_gt(curl(out, f), curl(cruise, f) + 20.0, f + " pulls the blade")
	assert_almost_eq(curl(out, "ring"), curl(cruise, "ring"), 2.0, "the others hold on as before")


func test_breathing_is_bigger_when_working_hard() -> void:
	var swing := func(sprinting: bool, pedaling: bool) -> float:
		ride(2.0, state(10.0), pedaling, sprinting)
		var lo := INF
		var hi := -INF
		for i in 240:
			body.advance(state(10.0), pedaling, sprinting, 0.0, 0.0, DT)
			var out := body.solve(contacts(0.0))
			var chest: Vector3 = out.bones.spine_03 * Vector3.UP
			var angle := atan2(-chest.z, chest.y)
			lo = minf(lo, angle)
			hi = maxf(hi, angle)
		return hi - lo
	var easy: float = swing.call(false, false)
	var hard: float = swing.call(true, true)
	assert_gt(easy, deg_to_rad(0.5), "a little breathing when coasting")
	assert_gt(hard, easy * 2.0, "much more in a sprint")


func test_stopped_rider_puts_the_left_foot_on_the_ground() -> void:
	ride(1.0, state(5.0))
	var first := ride(DT, state(0.0), false)
	assert_gt((first.ankle_l as Vector3).y, 0.2, "the foot does not teleport down")
	var out := ride(2.0, state(0.0), false, false, 0.0, RiderBody.READY_CRANK)
	assert_true(body.feet_down)
	assert_almost_eq((out.ankle_l as Vector3).y, body.ankle_height, 0.01, "left foot on the ground")
	assert_gt(body.ankle_height, (rest().foot_l.y - rest().shoe_sole.y) * body.scale - 0.001, "standing on the shoe's sole")
	assert_almost_eq(((out.foot_l as Basis) * Vector3.UP).angle_to(Vector3.UP), 0.0, 0.03, "sole flat on the road")
	assert_lt((out.ankle_l as Vector3).x, -0.18, "beside the bike")
	var pedal: Vector3 = contacts(RiderBody.READY_CRANK).pedal_r.origin
	assert_lt((out.ankle_r as Vector3).distance_to(pedal), 0.2, "right foot stays on its pedal")
	assert_lt(body.thigh + body.shank, (out.hip_l as Vector3).distance_to(out.ankle_l) + 0.08, "standing leg nearly straight")
	assert_gt(body.thigh + body.shank, (out.hip_l as Vector3).distance_to(out.ankle_l), "but reachable")


func test_feet_come_down_when_the_model_says_so_not_at_a_speed() -> void:
	var rolling := state(0.1)
	rolling.feet_down = false
	ride(1.0, rolling, false)
	assert_false(body.feet_down, "slow but still balanced: feet stay clipped in")
	var stopped := state(1.0)
	stopped.feet_down = true
	ride(DT, stopped, false)
	assert_true(body.feet_down)


func test_walking_backward_both_feet_down_and_alternating() -> void:
	ride(1.0, state(0.0), false)
	var out := ride(1.0, state(-0.8), false)
	assert_true(body.walking)
	var z_gap := []
	for i in 120:
		body.advance(state(-0.8), false, false, 0.0, 0.0, DT)
		out = body.solve(contacts(0.0))
		assert_lt((out.ankle_l as Vector3).y, body.ankle_height + t.walk_step_height_m + 0.01)
		assert_lt((out.ankle_r as Vector3).y, body.ankle_height + t.walk_step_height_m + 0.01)
		z_gap.append((out.ankle_l as Vector3).z - (out.ankle_r as Vector3).z)
	assert_gt(z_gap.max(), 0.15, "left foot leads at times")
	assert_lt(z_gap.min(), -0.15, "right foot leads at others")


## How far a bone's frame is turned to the right about the vertical, in degrees (pitch and roll do not change it).
func turned_deg(basis: Basis) -> float:
	var right := basis * Vector3.RIGHT
	return rad_to_deg(atan2(right.z, right.x))


func test_looking_around_turns_head_neck_and_upper_back_but_not_hands_or_feet() -> void:
	var ahead := ride(1.5, state(9.0), true)
	body.gaze = Vector2(deg_to_rad(90.0), 0.0)
	var out := ride(1.5, state(9.0), true)
	var head := turned_deg(out.bones.Head)
	var neck := turned_deg(out.bones.neck_01)
	var back := turned_deg(out.bones.spine_03)
	assert_almost_eq(head, 90.0, 3.0, "the head looks over the right shoulder")
	assert_between(neck, 15.0, head - 15.0, "the neck turns part of the way")
	assert_between(back, 3.0, neck - 5.0, "the upper back a little")
	assert_lt(back, 20.0, "but not much: the shoulders stay square to the bars")
	for key in ["wrist_l", "wrist_r", "ankle_l", "ankle_r", "pelvis"]:
		assert_almost_eq(out[key], ahead[key], Vector3.ONE * 0.002, key)


func test_the_head_only_turns_as_far_as_the_gaze_allows_and_never_snaps() -> void:
	body.gaze = Vector2(deg_to_rad(80.0), deg_to_rad(15.0))
	var last := ride(0.05, state(9.0), true).bones.Head as Basis
	var worst := 0.0
	for i in 90:
		var out := ride(DT, state(9.0), true)
		worst = maxf(worst, ((out.bones.Head as Basis) * last.inverse()).get_rotation_quaternion().get_angle())
		last = out.bones.Head
	assert_lt(rad_to_deg(worst), 10.0, "even a whole shoulder check from a standing start moves the head under ten degrees a frame")
	assert_almost_eq(turned_deg(last), 80.0, 3.0)


func test_looking_up_lifts_the_gaze() -> void:
	var level := ride(1.5, state(9.0), true)
	body.gaze = Vector2(0.0, deg_to_rad(25.0))
	var up := ride(1.5, state(9.0), true)
	var a: Vector3 = level.bones.Head * Vector3(0, 0, -1)
	var b: Vector3 = up.bones.Head * Vector3(0, 0, -1)
	assert_gt(b.y, a.y + 0.2)


func test_no_gaze_changes_nothing_at_all() -> void:
	var a := ride(1.0, state(9.0), true)
	var other := RiderBody.new(fit, t, rest())
	other.gaze = Vector2.ZERO
	var out := {}
	for i in int(1.0 / DT):
		var roll := other.advance(state(9.0), true, false, 0.0, 0.0, DT)
		out = other.solve(contacts(0.0, 0.0, roll))
	assert_eq(out.bones.Head, a.bones.Head)
	assert_eq(out.bones.spine_03, a.bones.spine_03)
