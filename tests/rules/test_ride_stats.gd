extends GutTest


func test_tracks_top_and_average_speed() -> void:
	var s := RideStats.new()
	s.sample(4.0, 0.0, 0.0, 3.0, true)
	s.sample(8.0, 0.0, 0.0, 3.0, true)
	assert_eq(s.top_speed, 8.0)
	assert_almost_eq(s.average_speed(), 6.0, 0.001)


func test_slowest_climb_only_counts_climbs_after_the_start() -> void:
	var s := RideStats.new()
	s.sample(1.0, 0.08, 0.0, 3.0, false)  # standing start: ignored
	s.sample(2.0, 0.0, 0.0, 3.0, true)  # flat: ignored
	s.sample(5.0, 0.06, 0.0, 3.0, true)
	s.sample(3.0, 0.09, 0.0, 3.0, true)
	assert_eq(s.slowest_climb, 3.0)


func test_worst_off_is_the_largest_excess_over_half_width() -> void:
	var s := RideStats.new()
	s.sample(5.0, 0.0, 2.0, 4.0, true)
	s.sample(5.0, 0.0, 5.0, 3.0, true)
	s.sample(5.0, 0.0, 6.0, 8.0, true)
	assert_eq(s.worst_off, 5.0)
	assert_eq(s.worst_half_width, 3.0)


func test_a_clean_finished_ride_has_no_problems() -> void:
	var s := RideStats.new()
	s.sample(5.0, 0.0, 1.0, 3.0, true)
	assert_eq(s.problems(0, true).size(), 0)


func test_problems_name_each_failure() -> void:
	var s := RideStats.new()
	s.sample(5.0, 0.0, 6.0, 3.0, true)
	var p := s.problems(2, false)
	assert_eq(p.size(), 3)
	assert_true("respawned" in " ".join(p))
	assert_true("off the road" in " ".join(p))
	assert_true("no lap" in " ".join(p))
