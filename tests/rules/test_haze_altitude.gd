extends GutTest


func test_ground_level_keeps_the_full_haze() -> void:
	assert_eq(HazeAltitude.height_scale(0.0, 150.0), 1.0)


func test_haze_thins_linearly_with_the_viewpoint_altitude() -> void:
	assert_almost_eq(HazeAltitude.height_scale(75.0, 150.0), 0.5, 0.0001)


func test_high_viewpoints_see_no_height_haze() -> void:
	assert_eq(HazeAltitude.height_scale(450.0, 150.0), 0.0)


func test_a_zero_fade_height_turns_the_fade_off() -> void:
	assert_eq(HazeAltitude.height_scale(450.0, 0.0), 1.0)
