extends GutTest
## Riders are placed in the right-hand lane, as on a US road, not on the center line.


func test_heading_north_moves_east_to_the_middle_of_the_right_lane() -> void:
	var p := Lane.right_lane_point(10.0, 20.0, 0.0, 4.0)
	assert_almost_eq(p.x, 12.0, 0.001)
	assert_almost_eq(p.y, 20.0, 0.001)


func test_heading_east_moves_south() -> void:
	var p := Lane.right_lane_point(0.0, 0.0, PI / 2.0, 4.0)
	assert_almost_eq(p.x, 0.0, 0.001)
	assert_almost_eq(p.y, 2.0, 0.001)


func test_a_narrow_path_keeps_the_center() -> void:
	var p := Lane.right_lane_point(5.0, 5.0, 1.0, Lane.MIN_TWO_LANE_HALF_WIDTH_M - 0.1)
	assert_eq(p, Vector2(5.0, 5.0))
