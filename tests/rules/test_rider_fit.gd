extends GutTest

var fit: RiderFit
var t := Tuning.new()


func before_each() -> void:
	fit = RiderFit.load_default()


func _knee_angle_deg(hip: Vector3, knee: Vector3, ankle: Vector3) -> float:
	return rad_to_deg((hip - knee).angle_to(ankle - knee))


func _leg(crank: float, side: float = 1.0) -> Dictionary:
	var hip := Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, side * RiderFit.HIP_HALF_SPACING)
	return fit.solve_leg(hip, crank, side)


func test_default_fit_loads_with_the_bike_numbers() -> void:
	assert_not_null(fit)
	assert_almost_eq(fit.joint("bb").x, 0.0, 0.0001)
	assert_almost_eq(fit.joint("rear_axle").y, 0.072, 0.0001)
	assert_almost_eq(fit.crank_length, 0.17, 0.0001)


func test_unknown_variant_is_null_and_known_variants_scale_segments() -> void:
	assert_null(RiderFit.load_default("nobody"))
	var climber := RiderFit.load_default("climber")
	assert_almost_eq(climber.thigh, fit.thigh * 0.966, 0.0001)


func test_leg_reaches_the_pedal_at_bottom_dead_center_with_a_pro_knee_angle() -> void:
	var leg := _leg(0.0)
	var hip := Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, RiderFit.HIP_HALF_SPACING)
	assert_almost_eq(leg.reach_error, 0.0, 0.0005)
	assert_between(_knee_angle_deg(hip, leg.knee, leg.ankle), 140.0, 150.0)
	assert_almost_eq(rad_to_deg(leg.foot_toe_down), 15.0, 0.1)


func test_leg_reaches_every_crank_angle_and_toe_goes_up_at_the_top() -> void:
	for i in 36:
		assert_almost_eq(_leg(i * TAU / 36.0).reach_error, 0.0, 0.0005, "crank step %d" % i)
	assert_almost_eq(rad_to_deg(_leg(PI).foot_toe_down), -5.0, 0.1)


func test_knee_angle_at_top_dead_center_is_tightly_flexed() -> void:
	var hip := Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, RiderFit.HIP_HALF_SPACING)
	var leg := _leg(PI)
	assert_between(_knee_angle_deg(hip, leg.knee, leg.ankle), 65.0, 90.0)


func test_segments_keep_their_lengths() -> void:
	var leg := _leg(1.0)
	var hip := Vector3(fit.pose("hoods_cruise").hip.x, fit.pose("hoods_cruise").hip.y, RiderFit.HIP_HALF_SPACING)
	assert_almost_eq(hip.distance_to(leg.knee), fit.thigh, 0.0005)
	assert_almost_eq(leg.knee.distance_to(leg.ankle), fit.shank, 0.0005)


func test_arms_reach_the_hoods_with_a_racers_bent_elbow() -> void:
	var arm := fit.solve_arm_for_pose(fit.pose("hoods_cruise"), 1.0)
	assert_almost_eq(arm.reach_error, 0.0, 0.0005)
	assert_between(arm.elbow_flexion_deg, 40.0, 60.0)


func test_the_file_elbow_bend_is_the_one_its_torso_angle_closes_on() -> void:
	for name in ["hoods_cruise", "drops", "out_of_saddle_climb"]:
		var p := fit.pose(name)
		assert_almost_eq(p.elbow_flexion_deg, fit.solve_arm_for_pose(p, 1.0).elbow_flexion_deg, 1.0, name)


func test_every_pose_closes_on_its_grip_without_locked_arms() -> void:
	for name in ["hoods_cruise", "drops", "climb_seated_tops", "aero_tuck", "coast_corner"]:
		var arm := fit.solve_arm_for_pose(fit.pose(name), 1.0)
		assert_almost_eq(arm.reach_error, 0.0, 0.0005, name)
		assert_gt(arm.elbow_flexion_deg, 8.0, "%s never locked" % name)


func test_poses_match_the_file_torso_angles() -> void:
	assert_almost_eq(fit.pose("hoods_cruise").torso_deg, 34.0, 0.01)
	assert_almost_eq(fit.pose("drops").torso_deg, 29.2, 0.01)
	assert_almost_eq(fit.pose("aero_tuck").torso_deg, 27.6, 0.01)
	assert_almost_eq(fit.pose("out_of_saddle_climb").torso_deg, 40.0, 0.01)


func test_shoulders_sit_where_the_file_puts_them() -> void:
	var p := fit.pose("hoods_cruise")
	var s := fit.shoulder_xy(p)
	assert_almost_eq(s.x, 0.244, 0.003)
	assert_almost_eq(s.y, 1.082, 0.003)


func test_blend_ends_are_the_poses_and_the_middle_is_between() -> void:
	var a := fit.pose("hoods_cruise")
	var b := fit.pose("drops")
	assert_eq(RiderFit.blend(a, b, 0.0).torso_deg, a.torso_deg)
	assert_eq(RiderFit.blend(a, b, 1.0).torso_deg, b.torso_deg)
	assert_between(RiderFit.blend(a, b, 0.5).torso_deg, 29.2, 34.0)


func test_pose_choice_follows_what_the_rider_is_doing() -> void:
	assert_eq(RiderFit.choose_pose(t, 10.0, true, true, 0.0, 0.0), "drops", "sprinting")
	assert_eq(RiderFit.choose_pose(t, 16.0, false, false, -0.06, 0.0), "aero_tuck", "coasting fast")
	assert_eq(RiderFit.choose_pose(t, 10.0, false, false, 0.0, 0.3), "coast_corner", "coasting leaned")
	assert_eq(RiderFit.choose_pose(t, 6.0, false, true, 0.07, 0.0), "climb_seated_tops", "climbing")
	assert_eq(RiderFit.choose_pose(t, 10.0, false, true, 0.0, 0.0), "hoods_cruise", "cruising")


func test_coasting_crank_puts_the_outside_pedal_down_in_a_corner_and_level_in_a_tuck() -> void:
	# leaning right: inside is right, so the LEFT pedal is down, which is crank angle pi for the right crank
	assert_almost_eq(RiderFit.coast_crank("coast_corner", 0.4, 1.0), PI, 0.001)
	assert_almost_eq(RiderFit.coast_crank("coast_corner", -0.4, 1.0), 0.0, 0.001)
	assert_almost_eq(absf(sin(RiderFit.coast_crank("aero_tuck", 0.0, 1.0))), 1.0, 0.001)
