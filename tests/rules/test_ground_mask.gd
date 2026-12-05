extends GutTest


func _mask() -> GroundMask:
	var areas := [
		{"kind": "wood", "polygon": [[0, 0], [30, 0], [30, 30], [0, 30]]},
		{"kind": "sand", "polygon": [[20, 20], [60, 20], [60, 60], [20, 60]]},
		{"kind": "grass", "polygon": [[70, 70], [90, 70], [90, 90], [70, 90]]},
	]
	return GroundMask.new(Vector2.ZERO, 3.0, 40, 40, areas)


func test_each_kind_lands_in_its_own_channel() -> void:
	var m := _mask()
	assert_eq(m.value_at(9.0, 9.0, 0), 255)
	assert_eq(m.value_at(45.0, 45.0, 1), 255)
	assert_eq(m.value_at(80.0, 80.0, 3), 255)


func test_later_polygons_replace_earlier_ones() -> void:
	var m := _mask()
	assert_eq(m.value_at(24.0, 24.0, 1), 255)
	assert_eq(m.value_at(24.0, 24.0, 0), 0)


func test_uncovered_ground_is_empty() -> void:
	assert_eq(_mask().value_at(100.0, 10.0, 0), 0)


func test_image_matches_grid_size() -> void:
	var img := _mask().to_image()
	assert_eq(img.get_width(), 40)
	assert_eq(img.get_height(), 40)


func test_sand_overrides_a_later_listed_lawn() -> void:
	var areas := [
		{"kind": "sand", "polygon": [[0, 0], [30, 0], [30, 30], [0, 30]]},
		{"kind": "grass", "polygon": [[0, 0], [30, 0], [30, 30], [0, 30]]},
	]
	var m := GroundMask.new(Vector2.ZERO, 3.0, 20, 20, areas)
	assert_eq(m.value_at(9.0, 9.0, 1), 255)
	assert_eq(m.value_at(9.0, 9.0, 3), 0)


func test_a_huge_grass_polygon_is_the_park_not_a_lawn() -> void:
	var areas := [{"kind": "grass", "polygon": [[0, 0], [2000, 0], [2000, 2000], [0, 2000]]}]
	var m := GroundMask.new(Vector2.ZERO, 3.0, 100, 100, areas)
	assert_eq(m.value_at(50.0, 50.0, 3), 0)
