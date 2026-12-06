extends GutTest


func test_frame_summary_median_percentile_and_worst() -> void:
	var tr := RideTrace.new()
	for i in 100:
		tr.frame(i * 0.0167, 16.0 + (i % 2))
	tr.frame(1.7, 40.0)
	var s := tr.frame_summary()
	assert_almost_eq(s.median_ms, 17.0, 0.001)
	assert_almost_eq(s.worst_ms, 40.0, 0.001)
	assert_almost_eq(s.p99_ms, 17.0, 0.001)


func test_worst_frame_near_each_crossing() -> void:
	var tr := RideTrace.new()
	for i in 600:
		var t := i / 60.0
		tr.frame(t, 30.0 if i == 125 else (25.0 if i == 300 else 16.0))
	tr.crossing(2.0, Vector2i(0, 0), Vector2i(1, 0))
	tr.crossing(8.0, Vector2i(1, 0), Vector2i(2, 0))
	var near := tr.worst_near_crossings(2.0)
	assert_eq(near.size(), 2)
	assert_almost_eq(near[0], 30.0, 0.001)
	assert_almost_eq(near[1], 16.0, 0.001, "the 25 ms frame is 3 s before the second crossing")


func test_height_steps_near_seams_against_mid_tile() -> void:
	var tr := RideTrace.new()
	for i in 200:
		tr.height(i / 60.0, 0.1 * i, 0.1 * i, i >= 100 and i < 110)
	tr.height(200 / 60.0, 20.5, 20.5, false)
	var s := tr.height_summary()
	assert_almost_eq(s.seam_step_m, 0.1, 0.0001)
	assert_almost_eq(s.mid_step_m, 0.6, 0.0001)
	assert_eq(s.seam_ticks, 10)


func test_events_are_kept_in_order_for_the_csv() -> void:
	var tr := RideTrace.new()
	tr.frame(0.0, 16.0)
	tr.event(0.0, "load 1_2")
	tr.frame(0.016, 16.0)
	assert_eq(tr.frames_csv().split("\n")[0], "t_s,frame_ms,event")
	assert_true(tr.frames_csv().contains("load 1_2"))


func test_frames_marked_as_not_counted_stay_in_the_csv_but_out_of_the_summary() -> void:
	var tr := RideTrace.new()
	for i in 10:
		tr.frame(i / 60.0, 16.0)
	tr.frame(0.2, 90.0, false)  # a screenshot's readback
	assert_almost_eq(tr.frame_summary().worst_ms, 16.0, 0.001)
	assert_eq(tr.frame_summary().frames, 10)
	assert_true(tr.frames_csv().contains("90.000"))
