extends GutTest


func _mask() -> FootprintMask:
	var boxes := [[[10, 10], [30, 10], [30, 20], [10, 20]]]
	return FootprintMask.new(Rect2(0, 0, 100, 100), 2.0, boxes, 1.0)


func test_inside_a_footprint_is_covered() -> void:
	assert_true(_mask().covers(20.0, 15.0))


func test_margin_grows_the_footprint() -> void:
	var m := _mask()
	assert_true(m.covers(9.0, 15.0))
	assert_false(m.covers(5.0, 15.0))


func test_far_away_is_open() -> void:
	assert_false(_mask().covers(80.0, 80.0))


func test_outside_the_bounds_is_open() -> void:
	assert_false(_mask().covers(-50.0, 500.0))
