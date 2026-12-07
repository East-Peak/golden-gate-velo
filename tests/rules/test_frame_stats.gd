extends GutTest


func test_average_fps_is_frames_over_total_time() -> void:
	var f := FrameStats.new()
	for i in 60:
		f.add(1.0 / 60.0)
	assert_almost_eq(f.average_fps(), 60.0, 0.01)


func test_one_percent_low_averages_the_slowest_one_percent_of_frames() -> void:
	var f := FrameStats.new()
	for i in 198:
		f.add(0.010)
	f.add(0.050)
	f.add(0.030)  # the worst 1 percent of 200 frames is these two
	assert_almost_eq(f.one_percent_low_fps(), 25.0, 0.01)  # mean 40 ms


func test_one_percent_low_uses_at_least_one_frame() -> void:
	var f := FrameStats.new()
	f.add(0.010)
	f.add(0.020)
	assert_almost_eq(f.one_percent_low_fps(), 50.0, 0.01)


func test_empty_stats_read_zero() -> void:
	var f := FrameStats.new()
	assert_eq(f.average_fps(), 0.0)
	assert_eq(f.one_percent_low_fps(), 0.0)


func test_the_median_is_the_middle_frames_rate() -> void:
	var s := FrameStats.new()
	for t in [0.010, 0.020, 0.040, 0.010, 0.010]:
		s.add(t)
	assert_almost_eq(s.median_fps(), 100.0, 0.001)
	assert_eq(FrameStats.new().median_fps(), 0.0)
