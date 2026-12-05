extends GutTest


func _all_open(_x: float, _z: float) -> bool:
	return false


func test_same_seed_gives_same_trees() -> void:
	var rect := Rect2(0, 0, 100, 100)
	var a := TreeScatter.scatter(rect, 7, 6.0, func(_x, _z): return 1.0, _all_open)
	var b := TreeScatter.scatter(rect, 7, 6.0, func(_x, _z): return 1.0, _all_open)
	assert_eq(a, b)


func test_count_is_close_to_area_over_spacing_squared() -> void:
	var pts := TreeScatter.scatter(Rect2(0, 0, 120, 120), 3, 6.0, func(_x, _z): return 1.0, _all_open)
	assert_between(pts.size(), 300, 500)


func test_blocked_points_never_get_a_tree() -> void:
	var blocked := func(x: float, _z: float) -> bool: return x < 50.0
	var pts := TreeScatter.scatter(Rect2(0, 0, 100, 100), 3, 6.0, func(_x, _z): return 1.0, blocked)
	assert_gt(pts.size(), 50)
	for p in pts:
		assert_gte(p.x, 50.0)


func test_probability_thins_the_forest() -> void:
	var full := TreeScatter.scatter(Rect2(0, 0, 100, 100), 3, 6.0, func(_x, _z): return 1.0, _all_open)
	var thin := TreeScatter.scatter(Rect2(0, 0, 100, 100), 3, 6.0, func(_x, _z): return 0.25, _all_open)
	assert_lt(thin.size(), full.size() * 0.5)
	assert_gt(thin.size(), 0)


func test_trees_stay_inside_the_rect() -> void:
	var rect := Rect2(40, 60, 50, 50)
	for p in TreeScatter.scatter(rect, 1, 5.0, func(_x, _z): return 1.0, _all_open):
		assert_true(rect.has_point(Vector2(p.x, p.y)))


func test_street_trees_sit_beside_the_road_on_both_sides() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	var trees := TreeScatter.along(pts, 12.0, 6.0, _all_open)
	assert_gt(trees.size(), 10)
	var left := 0
	for t in trees:
		assert_almost_eq(absf(t.y), 6.0, 0.01)
		if t.y < 0.0:
			left += 1
	assert_gt(left, 3)
	assert_lt(left, trees.size() - 3)
