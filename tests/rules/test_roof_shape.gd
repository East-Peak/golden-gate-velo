extends GutTest


func _rect(w: float, d: float, angle: float = 0.0, c := Vector2(10, 20)) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(-w, -d), Vector2(w, -d), Vector2(w, d), Vector2(-w, d)])
	for i in pts.size():
		pts[i] = pts[i].rotated(angle) + c
	return pts


func test_oriented_box_of_a_rotated_rectangle_recovers_its_size() -> void:
	var obb := RoofShape.oriented_box(_rect(10.0, 4.0, 0.6))
	assert_almost_eq(maxf(obb.half.x, obb.half.y), 10.0, 0.01)
	assert_almost_eq(minf(obb.half.x, obb.half.y), 4.0, 0.01)
	assert_almost_eq(obb.center.x, 10.0, 0.01)
	assert_almost_eq(obb.center.y, 20.0, 0.01)


func test_long_axis_is_first() -> void:
	var obb := RoofShape.oriented_box(_rect(3.0, 9.0, 1.1))
	assert_gt(obb.half.x, obb.half.y)


func test_small_rectangle_gets_a_pitched_roof() -> void:
	assert_eq(RoofShape.plan(_rect(7.0, 5.0)).kind, "hip")


func test_wide_rectangle_is_flat_with_parapet() -> void:
	assert_eq(RoofShape.plan(_rect(40.0, 30.0)).kind, "flat")


func test_l_shape_is_flat() -> void:
	var l := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 6), Vector2(6, 6), Vector2(6, 20), Vector2(0, 20)])
	assert_eq(RoofShape.plan(l).kind, "flat")


func test_hip_roof_ridge_rises_and_is_shorter_than_the_eave_box() -> void:
	var roof := RoofShape.roof_triangles(_rect(8.0, 4.0), "hip", 6.0, 0.5)
	assert_gt(roof.size(), 0)
	assert_eq(roof.size() % 3, 0)
	var top := -INF
	for v in roof:
		top = maxf(top, v.y)
	assert_gt(top, 6.5)
	assert_lt(top, 11.0)


func test_gable_roof_has_two_gable_end_triangles() -> void:
	var r := RoofShape.gable_ends(_rect(8.0, 4.0), 6.0)
	assert_eq(r.size(), 6)
