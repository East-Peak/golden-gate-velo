extends GutTest

## A 1000 m loop with gates at 0, 250, 500, 750 m.
var timer: LapTimer


func before_each() -> void:
	timer = LapTimer.new([0.0, 250.0, 500.0, 750.0], 1000.0)


func _ride(from_m: float, to_m: float, start_t: float, speed: float) -> float:
	var t := start_t
	var d := from_m
	while d < to_m:
		d += speed * 0.1
		t += 0.1
		timer.update(fposmod(d, 1000.0), t)
	return t


func test_timer_does_not_run_until_the_first_gate() -> void:
	timer.update(100.0, 1.0)
	assert_false(timer.running)
	assert_eq(timer.current_time(5.0), 0.0)


func test_crossing_the_start_gate_starts_the_clock() -> void:
	timer.update(990.0, 1.0)
	timer.update(5.0, 2.0)
	assert_true(timer.running)
	assert_almost_eq(timer.current_time(12.0), 10.0, 0.001)


func test_full_lap_records_time_and_best() -> void:
	timer.update(995.0, 0.0)
	var t := _ride(995.0, 2000.0, 0.0, 20.0)
	assert_eq(timer.laps, 1)
	assert_almost_eq(timer.last_lap, 50.0, 0.6)
	assert_almost_eq(timer.best_lap, timer.last_lap, 0.0001)
	assert_gt(t, 0.0)


func test_best_lap_keeps_the_faster_one() -> void:
	timer.update(995.0, 0.0)
	_ride(995.0, 2000.0, 0.0, 20.0)
	var fast := timer.best_lap
	_ride(2000.0, 3000.0, 60.0, 10.0)
	assert_eq(timer.laps, 2)
	assert_eq(timer.best_lap, fast)
	assert_gt(timer.last_lap, fast)


func test_skipping_a_gate_does_not_count_the_lap() -> void:
	timer.update(995.0, 0.0)
	timer.update(5.0, 0.5)
	timer.update(240.0, 10.0)
	timer.update(260.0, 11.0)
	timer.update(760.0, 30.0)  # skipped the 500 m gate (a shortcut)
	timer.update(770.0, 31.0)
	timer.update(5.0, 40.0)
	assert_eq(timer.laps, 0)


func test_a_jump_in_progress_such_as_a_respawn_is_not_a_crossing() -> void:
	timer.update(995.0, 0.0)
	timer.update(5.0, 1.0)
	timer.update(600.0, 2.0)
	timer.update(990.0, 3.0)
	timer.update(10.0, 4.0)
	assert_eq(timer.laps, 0)


func test_reverse_direction_never_advances_gates() -> void:
	timer.update(5.0, 0.0)
	timer.update(995.0, 1.0)
	timer.update(5.0, 2.0)
	assert_eq(timer.laps, 0)


func test_events_are_reported() -> void:
	timer.update(995.0, 0.0)
	assert_eq(timer.update(5.0, 1.0), LapTimer.Event.START)
	timer.update(240.0, 4.0)
	assert_eq(timer.update(255.0, 5.0), LapTimer.Event.GATE)
