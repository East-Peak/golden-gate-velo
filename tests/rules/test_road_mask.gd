extends GutTest


func _mask() -> RoadMask:
	var roads := [
		{"kind": "residential", "width_m": 8.0, "points": [[0, 0, 50], [100, 0, 50]]},
		{"kind": "footway", "width_m": 2.0, "points": [[50, 0, 0], [50, 0, 50]]},
	]
	return RoadMask.bake(roads, Rect2(0, 0, 100, 100), 1.0)


func test_center_of_the_road_is_inside_and_far_ground_is_outside() -> void:
	var m := _mask()
	assert_lt(m.edge_distance_at(30.0, 50.0), -3.5)
	assert_gt(m.edge_distance_at(30.0, 80.0), 3.0)


func test_edge_distance_is_about_zero_at_the_road_edge() -> void:
	var m := _mask()
	assert_almost_eq(m.edge_distance_at(30.0, 54.0), 0.0, 1.0)


func test_footway_is_flagged_as_a_path() -> void:
	var m := _mask()
	assert_eq(m.class_at(50.0, 25.0), RoadMask.PATH)
	assert_eq(m.class_at(30.0, 50.0), RoadMask.ROAD)


func test_distance_to_any_road_for_tree_clearance() -> void:
	var m := _mask()
	assert_lt(m.center_distance_at(30.0, 53.0), 4.0)
	assert_gt(m.center_distance_at(30.0, 90.0), 10.0)


func test_image_encodes_distance_in_the_red_channel_around_mid_gray() -> void:
	var img := _mask().to_image()
	assert_eq(img.get_width(), 101)
	var inside := img.get_pixel(30, 50).r
	var outside := img.get_pixel(30, 90).r
	assert_lt(inside, 0.5)
	assert_gt(outside, 0.5)
