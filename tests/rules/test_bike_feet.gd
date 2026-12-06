extends GutTest
## Feet down: what a rider does below riding speed. Brake then walk the bike backward, pivot it in
## place with the bars, and let it roll back down ground too steep to hold. Every change eases in.

const DT := 1.0 / 60.0

var t: Tuning


func before_each() -> void:
	t = Tuning.new()


func _run(s: BikeState, inp: BikeInput, g: BikeGround, seconds: float) -> BikeState:
	for i in int(round(seconds / DT)):
		s = BikeModel.step(s, inp, g, t, DT)
	return s


func _max_speed_step(s: BikeState, inp: BikeInput, g: BikeGround, seconds: float) -> float:
	var worst := 0.0
	for i in int(round(seconds / DT)):
		var before := s.speed
		s = BikeModel.step(s, inp, g, t, DT)
		worst = maxf(worst, absf(s.speed - before))
	return worst


func test_brake_held_after_stopping_walks_the_bike_backward() -> void:
	var s := _run(BikeState.at(0, 0, 0, 5.0), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 5.0)
	assert_almost_eq(s.speed, -t.walk_back_speed_ms, 0.05, "walking back at the walking speed")
	assert_gt(s.z, 0.0, "moved backward (south, behind a north-facing bike) past where it stopped")


func test_walking_back_eases_in_without_a_jump() -> void:
	var step := _max_speed_step(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 3.0)
	assert_lt(step, 0.05, "no speed step bigger than 0.05 m/s per tick")
	var early := _run(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 0.1)
	assert_gt(early.speed, -t.walk_back_speed_ms * 0.5, "still easing in after 0.1 s")


func test_letting_go_of_the_brake_stops_the_walk_softly() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 3.0)
	assert_lt(_max_speed_step(s, BikeInput.make(0.0), BikeGround.make(0.0), 2.0), 0.05)
	s = _run(s, BikeInput.make(0.0), BikeGround.make(0.0), 2.0)
	assert_eq(s.speed, 0.0)


func test_pedaling_while_walking_back_rides_off_forward() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 3.0)
	s = _run(s, BikeInput.make(t.steady_watts), BikeGround.make(0.0), 3.0)
	assert_gt(s.speed, 3.0)


func test_brakes_alone_still_slow_a_moving_bike_at_the_brake_rate() -> void:
	var s := _run(BikeState.at(0, 0, 0, 14.0), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 1.0)
	assert_between(14.0 - s.speed, t.brake_decel_ms2 * 0.9, t.brake_decel_ms2 * 1.4)


func test_reverse_has_no_cadence_and_the_wheel_turns_backward() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 2.0)
	var wheel := s.wheel
	s = BikeModel.step(s, BikeInput.make(0.0, 1.0), BikeGround.make(0.0), t, DT)
	assert_eq(s.cadence_rpm, 0.0)
	assert_almost_eq(wrapf(s.wheel - wheel, -PI, PI), s.speed / Drivetrain.WHEEL_RADIUS_M * DT, 0.0001)


func test_steering_at_a_standstill_pivots_the_bike_in_place() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), 1.0)
	assert_gt(s.heading, deg_to_rad(t.pivot_rate_dps) * 0.6, "turned right on the spot")
	assert_almost_eq(Vector2(s.x, s.z).length(), 0.0, 0.001, "without going anywhere")
	assert_eq(s.lean, 0.0)


func test_pivot_eases_in_with_the_bars() -> void:
	var s := BikeState.new()
	var worst := 0.0
	for i in 60:
		var before := s.yaw_rate
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
		worst = maxf(worst, absf(s.yaw_rate - before))
	assert_lt(worst, 0.1, "yaw rate builds over several ticks")


func test_steering_while_walking_back_still_pivots_the_way_the_bars_point() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 1.0, 1.0), BikeGround.make(0.0), 2.0)
	assert_lt(s.speed, 0.0)
	assert_gt(s.heading, 0.5, "nose swung right")


func test_pulling_away_from_a_pivot_blends_into_riding_with_no_step_in_turn_rate() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), 1.0)
	var worst := 0.0
	for i in 240:
		var before := s.yaw_rate
		s = BikeModel.step(s, BikeInput.make(t.steady_watts, 0.0, 1.0), BikeGround.make(0.0), t, DT)
		worst = maxf(worst, absf(s.yaw_rate - before))
	assert_gt(s.speed, 2.0)
	assert_lt(worst, 0.1)


func test_holds_on_a_moderate_hill_with_feet_down() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.12), 5.0)
	assert_eq(s.speed, 0.0)
	assert_eq(s.z, 0.0)


func test_a_stalled_bike_on_steep_ground_rolls_back_at_a_modest_speed() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.4, Surface.Kind.GRASS), 4.0)
	assert_lt(s.speed, -0.3, "rolling back")
	assert_gte(s.speed, -t.rollback_speed_ms - 0.01, "never faster than the feet-dragging cap")


func test_pedaling_too_steep_to_climb_rolls_back_instead_of_freezing() -> void:
	var s := _run(BikeState.at(0, 0, 0, 1.0), BikeInput.make(t.sprint_watts), BikeGround.make(0.8, Surface.Kind.GRASS), 4.0)
	assert_lt(s.speed, -0.3)


func test_rollback_eases_in_and_its_strength_grows_smoothly_with_the_grade() -> void:
	assert_lt(_max_speed_step(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.5, Surface.Kind.GRASS), 3.0), 0.05)
	var last := 0.0
	for k in 40:
		var grade := 0.1 + k * 0.01
		var s := _run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(grade, Surface.Kind.GRASS), 4.0)
		assert_lte(s.speed, last + 0.001, "steeper never rolls back slower (grade %.2f)" % grade)
		assert_gt(s.speed, last - 0.25, "no jump in rollback speed between nearby grades (%.2f)" % grade)
		last = s.speed


func test_steering_while_rolling_back_swings_the_bike_around() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.4, Surface.Kind.GRASS), 2.0)
	assert_gt(s.heading, 0.8)


func test_pointed_downhill_a_coasting_bike_still_rolls_forward() -> void:
	var s := _run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(-0.1), 3.0)
	assert_gt(s.speed, 2.0)


func test_feet_go_down_when_stopped_walking_or_rolling_back_and_up_when_riding() -> void:
	assert_true(_run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.0), 0.5).feet_down, "stopped")
	assert_true(_run(BikeState.new(), BikeInput.make(0.0, 1.0), BikeGround.make(0.0), 2.0).feet_down, "walking back")
	assert_true(_run(BikeState.new(), BikeInput.make(0.0), BikeGround.make(0.5, Surface.Kind.GRASS), 2.0).feet_down, "rolling back")
	assert_false(_run(BikeState.new(), BikeInput.make(t.steady_watts), BikeGround.make(0.0), 2.0).feet_down, "riding")
	assert_false(_run(BikeState.at(0, 0, 0, 8.0), BikeInput.make(0.0), BikeGround.make(0.0), 0.5).feet_down, "coasting")
