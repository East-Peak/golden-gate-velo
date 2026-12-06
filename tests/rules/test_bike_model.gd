extends GutTest
## Feel numbers are asserted here on purpose: if a default drifts, a test says so.
## Default tuning, 80 kg, CdA 0.32, Crr 0.005 on the road.
##   260 W flat steady state ~ 37.8 km/h; 750 W sprint ~ 55 km/h; 8% descent terminal ~ 63 km/h.

const DT := 1.0 / 60.0
const KMH := 1.0 / 3.6

var t: Tuning


func before_each() -> void:
	t = Tuning.new()


func _run(s: BikeState, inp: BikeInput, g: BikeGround, seconds: float) -> BikeState:
	for i in int(seconds / DT):
		s = BikeModel.step(s, inp, g, t, DT)
	return s


func _kmh(s: BikeState) -> float:
	return s.speed * 3.6


func test_flat_cruise_at_steady_power_is_a_believable_road_speed() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 120.0)
	assert_between(_kmh(s), 36.0, 40.0)


func test_sprint_power_reaches_at_least_55_kmh_on_the_flat() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.sprint_watts), BikeGround.make(0.0), 90.0)
	assert_between(_kmh(s), 54.5, 62.0)


func test_zero_to_30_kmh_in_about_five_seconds_at_keyboard_power() -> void:
	var rider := RiderPower.new(t)
	var s := BikeState.new()
	var elapsed := 0.0
	while _kmh(s) < 30.0 and elapsed < 15.0:
		s = BikeModel.step(s, BikeInput.make(rider.step(1.0, false, DT)), BikeGround.make(0.0), t, DT)
		elapsed += DT
	gut.p("0-30 km/h in %.2f s" % elapsed)
	assert_between(elapsed, 4.0, 6.0)


func test_standing_start_while_steering_turns_in_a_tight_circle_and_pulls_away() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.steady_watts, 0.0, 1.0), BikeGround.make(0.0), 2.0)
	assert_gt(s.speed, 2.0)
	assert_gt(s.heading, 0.5, "turned right")
	var early := _run(BikeState.new(), BikeInput.make(t.steady_watts, 0.0, 1.0), BikeGround.make(0.0), 0.5)
	assert_lt(absf(early.lean), deg_to_rad(t.max_lean_deg) * 0.5, "little lean at walking pace")
	assert_false(is_nan(s.x) or is_nan(s.z))


func test_low_speed_turn_follows_the_wheelbase_and_steer_angle() -> void:
	t.grip_mu = 1.4
	var s := _run(BikeState.at(0, 0, 0, 1.5), BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), 0.0)
	# bars to full lock first with no speed change worth speaking of, then read the yaw rate
	for i in 60:
		s.speed = 1.5
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
	var expected := 1.5 * tan(deg_to_rad(t.max_steer_angle_deg)) / t.wheelbase_m
	assert_almost_eq(s.yaw_rate, expected, expected * 0.1)


func test_lean_steering_matches_g_tan_lean_over_speed() -> void:
	var s := BikeState.at(0, 0, 0, 12.0)
	for i in 240:
		s.speed = 12.0
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
	var expected := 9.81 * tan(s.lean) / 12.0
	assert_almost_eq(s.yaw_rate, expected, expected * 0.05)
	assert_gt(rad_to_deg(s.lean), 20.0, "carves over properly at speed")
	assert_lte(rad_to_deg(s.lean), t.max_lean_deg + 0.01)


func test_slalom_swings_both_ways_without_exceeding_max_lean() -> void:
	var s := BikeState.at(0, 0, 0, 10.0)
	var lo := 0.0
	var hi := 0.0
	var peak := 0.0
	for i in 600:
		s.speed = 10.0
		var steer := 1.0 if ((i + 45) / 90) % 2 == 0 else -1.0
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, steer), BikeGround.make(0.0), t, DT)
		lo = minf(lo, s.heading)
		hi = maxf(hi, s.heading)
		peak = maxf(peak, absf(s.lean))
	assert_gt(hi, 0.3)
	assert_lt(lo, -0.3)
	assert_lte(rad_to_deg(peak), t.max_lean_deg + 0.01)


func test_release_to_straight_recovers_quickly() -> void:
	var s := BikeState.at(0, 0, 0, 12.0)
	for i in 120:
		s.speed = 12.0
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
	for i in 48:  # 0.8 s
		s.speed = 12.0
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 0.0), BikeGround.make(0.0), t, DT)
	assert_almost_eq(s.steer, 0.0, 0.001)
	assert_almost_eq(s.lean, 0.0, deg_to_rad(1.0))
	assert_almost_eq(s.yaw_rate, 0.0, 0.03)


func test_steer_is_smoothed_not_instant() -> void:
	var s := BikeModel.step(BikeState.at(0, 0, 0, 10.0), BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
	assert_between(s.steer, 0.01, 0.3)


func test_braking_into_a_corner_sheds_about_the_brake_decel() -> void:
	var s := BikeState.at(0, 0, 0, 14.0)
	s = _run(s, BikeInput.make(0.0, 1.0, 0.0), BikeGround.make(0.0), 1.0)
	var lost := 14.0 - s.speed
	assert_between(lost, t.brake_decel_ms2 * 0.9, t.brake_decel_ms2 * 1.4)


func test_brakes_stop_the_bike_before_it_walks_back() -> void:
	var s := BikeState.at(0, 0, 0, 5.0)
	var stopped_at := -1.0
	for i in 120:
		s = BikeModel.step(s, BikeInput.make(0.0, 1.0, 0.0), BikeGround.make(0.0), t, DT)
		if s.speed <= 0.0 and stopped_at < 0.0:
			stopped_at = i * DT
			assert_eq(s.speed, 0.0, "comes to a stop, not straight into reverse")
	assert_between(stopped_at, 0.7, 1.0)


func test_holds_on_a_hill_without_rolling_back() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.12), 5.0)
	assert_eq(s.speed, 0.0)
	assert_eq(s.x, 0.0)
	assert_eq(s.z, 0.0)


func test_pulls_away_uphill_from_a_standstill() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.12), 6.0)
	assert_gt(s.speed, 1.5)


func test_climb_pace_is_effort_not_a_wait() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.07), 120.0)
	assert_between(_kmh(s), 18.0, 30.0)


func test_descent_terminal_speed_is_fast() -> void:
	var s := _run(BikeState.at(0, 0, 0, 5.0), BikeInput.make(0.0), BikeGround.make(-0.08), 120.0)
	assert_between(_kmh(s), 60.0, 72.0)


func test_coasting_on_the_flat_loses_speed_slowly() -> void:
	var s := _run(BikeState.at(0, 0, 0, 10.0), BikeInput.make(0.0), BikeGround.make(0.0), 5.0)
	assert_between(s.speed, 7.0, 9.8)


func test_grip_limit_scrubs_speed_and_runs_wide_without_falling() -> void:
	t.grip_mu = 0.3
	var limit := 0.3 * 9.81
	var s := BikeState.at(0, 0, 0, 14.0)
	for i in 120:
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
		assert_lte(absf(s.yaw_rate) * s.speed, limit * 1.02 + 0.001)
	assert_lt(s.speed, 12.0, "scrubbed speed")
	assert_lte(absf(s.lean), deg_to_rad(t.max_lean_deg) + 0.001, "lean never beyond max: no falling")


func test_inside_the_grip_limit_speed_is_not_scrubbed_by_cornering() -> void:
	var a := BikeState.at(0, 0, 0, 8.0)
	var b := BikeState.at(0, 0, 0, 8.0)
	for i in 120:
		a = BikeModel.step(a, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
		b = BikeModel.step(b, BikeInput.make(0.0, 0.0, 0.0), BikeGround.make(0.0), t, DT)
	assert_almost_eq(a.speed, b.speed, 0.05)


func test_off_road_is_slow_and_has_less_grip_but_is_not_fatal() -> void:
	var road := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 60.0)
	var grass := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.0, Surface.Kind.GRASS), 60.0)
	assert_lt(grass.speed, road.speed * 0.6)
	assert_gt(grass.speed, 2.0)


func test_cadence_sits_in_a_human_range_and_crank_stops_when_coasting() -> void:
	var s := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 60.0)
	assert_between(s.cadence_rpm, 70.0, 100.0)
	var crank := s.crank
	s = BikeModel.step(s, BikeInput.make(0.0), BikeGround.make(0.0), t, DT)
	assert_eq(s.crank, crank)
	assert_gt(s.wheel, 0.0)


func test_position_advances_along_the_heading() -> void:
	var east := _run(BikeState.at(0, 0, PI / 2.0, 10.0), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 1.0)
	assert_gt(east.x, 9.0)
	assert_almost_eq(east.z, 0.0, 0.001)
	var north := _run(BikeState.at(0, 0, 0.0, 10.0), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 1.0)
	assert_lt(north.z, -9.0)


func test_same_inputs_give_identical_state() -> void:
	var a := BikeState.new()
	var b := BikeState.new()
	for i in 1200:
		var inp := BikeInput.make(260.0 + 400.0 * float(i % 300 < 60), float(i % 400 > 350), sin(i * 0.05))
		var g := BikeGround.make(0.03 * sin(i * 0.01))
		a = BikeModel.step(a, inp, g, t, DT)
		b = BikeModel.step(b, inp, g, t, DT)
	assert_eq(a.to_dict(), b.to_dict())


func test_step_does_not_mutate_its_input_state() -> void:
	var a := BikeState.at(1, 2, 0.5, 6.0)
	BikeModel.step(a, BikeInput.make(300.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
	assert_eq(a.to_dict(), BikeState.at(1, 2, 0.5, 6.0).to_dict())


func test_visual_terrain_exaggeration_never_changes_effort() -> void:
	var a := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.07), 20.0)
	t.terrain_exaggeration = 1.5
	var b := _run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.07), 20.0)
	assert_eq(a.to_dict(), b.to_dict())
