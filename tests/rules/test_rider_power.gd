extends GutTest

const DT := 1.0 / 60.0

var t: Tuning
var rider: RiderPower


func before_each() -> void:
	t = Tuning.new()
	rider = RiderPower.new(t)


func _run(seconds: float, pedal: float, sprint: bool) -> float:
	var w := 0.0
	for i in int(seconds / DT):
		w = rider.step(pedal, sprint, DT)
	return w


func test_no_input_is_no_power() -> void:
	assert_eq(_run(1.0, 0.0, false), 0.0)


func test_pedal_ramps_up_to_steady_power_rather_than_jumping() -> void:
	var early := _run(0.1, 1.0, false)
	assert_gt(early, 0.0)
	assert_lt(early, t.steady_watts * 0.5)
	assert_almost_eq(_run(2.0, 1.0, false), t.steady_watts, 0.5)


func test_power_falls_away_when_the_rider_stops() -> void:
	_run(2.0, 1.0, false)
	assert_lt(_run(0.1, 0.0, false), t.steady_watts)
	assert_eq(_run(1.5, 0.0, false), 0.0)


func test_partial_pedal_scales_steady_power() -> void:
	assert_almost_eq(_run(2.0, 0.5, false), t.steady_watts * 0.5, 0.5)


func test_sprint_reaches_sprint_power_and_drains_the_reserve() -> void:
	var full := rider.reserve_j
	assert_almost_eq(full, t.sprint_reserve_kj * 1000.0, 0.01)
	assert_almost_eq(_run(3.0, 1.0, true), t.sprint_watts, 1.0)
	assert_lt(rider.reserve_j, full)


func test_sprint_drain_matches_power_above_critical() -> void:
	_run(5.0, 1.0, true)
	var before := rider.reserve_j
	_run(1.0, 1.0, true)
	assert_almost_eq(before - rider.reserve_j, t.sprint_watts - t.critical_power_w, 15.0)


func test_empty_reserve_drops_to_steady_and_locks_sprint() -> void:
	_run(45.0, 1.0, true)
	assert_lt(rider.reserve_fraction(), 0.05)
	assert_false(rider.sprint_available())
	assert_almost_eq(_run(2.0, 1.0, true), t.steady_watts, 1.0)


func test_reserve_refills_below_critical_power_and_unlocks() -> void:
	_run(45.0, 1.0, true)
	_run(5.0, 0.0, false)
	assert_gt(rider.reserve_j, 0.0)
	assert_false(rider.sprint_available(), "stays locked until the re-arm fraction")
	_run(60.0, 0.0, false)
	assert_true(rider.sprint_available())
	assert_almost_eq(rider.reserve_j, t.sprint_reserve_kj * 1000.0, 0.01)


func test_steady_pedaling_below_critical_power_does_not_drain() -> void:
	_run(5.0, 1.0, true)
	_run(60.0, 1.0, false)
	assert_gt(rider.reserve_j, t.sprint_reserve_kj * 1000.0 * 0.9)


func test_reserve_fraction_is_zero_to_one() -> void:
	assert_eq(rider.reserve_fraction(), 1.0)
	_run(45.0, 1.0, true)
	assert_lt(rider.reserve_fraction(), 0.05)


func test_same_inputs_give_the_same_power() -> void:
	var other := RiderPower.new(t)
	for i in 600:
		assert_eq(rider.step(1.0, i % 200 < 80, DT), other.step(1.0, i % 200 < 80, DT))


func _extreme() -> void:
	t.steady_watts = 80.0
	t.sprint_watts = 1500.0
	t.power_release_s = 2.0
	t.power_ramp_s = 0.05
	t.sprint_reserve_kj = 60.0
	rider = RiderPower.new(t)


func test_release_from_a_sprint_ends_within_the_release_time_at_any_level() -> void:
	_extreme()
	_run(3.0, 1.0, true)
	assert_almost_eq(rider.power_w, 1500.0, 1.0)
	assert_eq(_run(t.power_release_s + 0.05, 0.0, false), 0.0, "stops pedaling in the release time, not 19x longer")


func test_release_fall_is_linear_in_the_power_released() -> void:
	_extreme()
	_run(3.0, 1.0, true)
	assert_almost_eq(_run(t.power_release_s * 0.5, 0.0, false), 750.0, 20.0)


func test_a_drained_reserve_is_never_overdrawn_at_slider_extremes() -> void:
	_extreme()
	t.sprint_reserve_kj = 2.0
	t.critical_power_w = 100.0
	rider = RiderPower.new(t)
	var balance := rider.capacity_j()
	var lowest := balance
	for i in 3600:
		var w := rider.step(1.0, true, DT)
		balance += (t.critical_power_w - w) * DT
		lowest = minf(lowest, balance)
	assert_gt(lowest, -1.0, "power above critical never exceeds the reserve that is left")
