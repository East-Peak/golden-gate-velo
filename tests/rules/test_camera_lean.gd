extends GutTest
## The chase camera's share of the lean: it rolls with the bike through its own lag, never past a
## readable cap, and slides a little to the outside so the bike leans into the corner ahead of it.

const DT := 1.0 / 60.0

var t := Tuning.new()


func test_roll_lags_the_lean_and_settles_on_it() -> void:
	var lagged := 0.0
	var lean := deg_to_rad(30.0)
	lagged = CameraLean.follow(lagged, lean, t.cam_roll_lag_s, DT)
	assert_between(lagged, 0.0, lean * 0.2, "one tick later the camera has barely moved")
	for i in 180:
		lagged = CameraLean.follow(lagged, lean, t.cam_roll_lag_s, DT)
	assert_almost_eq(lagged, lean, 0.001)


func test_roll_takes_its_share_of_the_lean_in_the_opposite_sense_up_to_a_cap() -> void:
	var small := deg_to_rad(5.0)
	assert_almost_eq(CameraLean.roll(small, t), -small * t.cam_roll_fraction, small * t.cam_roll_fraction * 0.05)
	var cap := deg_to_rad(t.cam_roll_max_deg)
	assert_between(CameraLean.roll(deg_to_rad(90.0), t), -cap, -cap * 0.97)
	assert_gte(t.cam_roll_fraction, 0.2, "the camera feels the lean")
	assert_lte(t.cam_roll_max_deg, 10.0, "the horizon stays readable")


func test_roll_cap_is_soft_not_a_kink() -> void:
	var last := 0.0
	var last_slope := INF
	for i in range(1, 400):
		var lean := deg_to_rad(i * 0.1)
		var r := absf(CameraLean.roll(lean, t))
		var slope := r - last
		assert_lte(slope, last_slope + 1e-7, "roll grows ever more gently toward the cap")
		last_slope = slope
		last = r


func test_camera_slides_to_the_outside_of_the_turn() -> void:
	var right := deg_to_rad(25.0)
	assert_lt(CameraLean.lateral(right, t), 0.0, "leaning right puts the camera to the left")
	assert_almost_eq(CameraLean.lateral(-right, t), -CameraLean.lateral(right, t), 0.0001)
	assert_lte(absf(CameraLean.lateral(deg_to_rad(90.0), t)), t.cam_lateral_shift_m + 0.0001)


func test_look_ahead_follows_the_turn_rate_up_to_its_cap() -> void:
	assert_almost_eq(CameraLean.look_ahead(0.1, t), 0.1 * t.cam_look_ahead_s, 0.0001)
	assert_almost_eq(CameraLean.look_ahead(10.0, t), deg_to_rad(t.cam_look_ahead_max_deg), 0.0001)
	assert_almost_eq(CameraLean.look_ahead(-10.0, t), -deg_to_rad(t.cam_look_ahead_max_deg), 0.0001)
	assert_gt(t.cam_look_ahead_lag_s, 0.05, "the look-ahead is filtered, not raw turn rate")


func test_roll_of_takes_any_share_and_cap() -> void:
	var small := deg_to_rad(5.0)
	assert_almost_eq(CameraLean.roll_of(small, 0.5, 18.0), -small * 0.5, small * 0.5 * 0.05)
	var cap := deg_to_rad(18.0)
	assert_between(CameraLean.roll_of(deg_to_rad(90.0), 0.5, 18.0), -cap, -cap * 0.97)
	assert_eq(CameraLean.roll_of(0.3, 0.5, 0.0), 0.0)
	assert_eq(CameraLean.roll(0.3, t), CameraLean.roll_of(0.3, t.cam_roll_fraction, t.cam_roll_max_deg), "the chase roll is the same rule")


func test_a_point_up_a_leaned_bike_sits_inside_the_turn_and_a_little_lower() -> void:
	assert_eq(CameraLean.over_stem(0.0, 1.0), Vector2.ZERO, "upright: straight above")
	var lean := deg_to_rad(30.0)
	var moved := CameraLean.over_stem(lean, 1.0)
	assert_almost_eq(moved.x, sin(lean), 1e-6, "toward the lean")
	assert_almost_eq(moved.y, 1.0 - cos(lean), 1e-6, "and lower")
	assert_almost_eq(CameraLean.over_stem(-lean, 1.0).x, -sin(lean), 1e-6, "left lean goes left")
