extends GutTest


func test_settles_on_the_target_in_its_settle_time_without_overshoot() -> void:
	var s := Spring.new(0.0, 0.5)
	var peak := 0.0
	for i in 30:
		peak = maxf(peak, s.step(1.0, 1.0 / 60.0))
	assert_between(s.value, 0.94, 1.0, "about 95 percent there at the settle time")
	for i in 120:
		peak = maxf(peak, s.step(1.0, 1.0 / 60.0))
	assert_almost_eq(s.value, 1.0, 0.001)
	assert_lte(peak, 1.0 + 1e-6, "critically damped: never past the target")


func test_starts_gently_so_nothing_snaps() -> void:
	var s := Spring.new(0.0, 0.5)
	s.step(1.0, 1.0 / 60.0)
	assert_lt(s.value, 0.02, "the first frame moves only a little (a first-order lag would move about 10 percent)")


func test_any_frame_rate_lands_in_the_same_place() -> void:
	var a := Spring.new(0.0, 0.3)
	var b := Spring.new(0.0, 0.3)
	for i in 30:
		a.step(1.0, 1.0 / 30.0)
	for i in 240:
		b.step(1.0, 1.0 / 240.0)
	assert_almost_eq(a.value, b.value, 0.001)


func test_zero_dt_snaps_for_teleports() -> void:
	var s := Spring.new(0.0, 0.5)
	s.step(3.0, 0.1)
	s.step(2.0, 0.0)
	assert_eq(s.value, 2.0)
	assert_eq(s.velocity, 0.0)


func test_works_on_vectors() -> void:
	var s := Spring.new(Vector3.ZERO, 0.2)
	for i in 120:
		s.step(Vector3(1, 2, 3), 1.0 / 60.0)
	assert_almost_eq(s.value, Vector3(1, 2, 3), Vector3.ONE * 0.001)
