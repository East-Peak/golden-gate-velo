extends GutTest


func _line(a: Vector2, b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, b])


func test_a_removed_owner_is_no_longer_found() -> void:
	var idx := SegmentIndex.new()
	idx.add_polyline(1, _line(Vector2(0, 0), Vector2(100, 0)))
	idx.add_polyline(2, _line(Vector2(0, 10), Vector2(100, 10)))
	assert_eq(idx.nearest(Vector2(50, 2)).owner, 1)
	idx.remove_owner(1)
	assert_eq(idx.nearest(Vector2(50, 2)).owner, 2)
	assert_eq(idx.within(Vector2(50, 2), 5.0).size(), 0)


func test_slots_of_removed_segments_are_reused() -> void:
	var idx := SegmentIndex.new()
	for i in 50:
		idx.add_polyline(i, PackedVector2Array([Vector2(0, i), Vector2(30, i), Vector2(60, i)]), PackedFloat32Array([1.0, 2.0, 3.0]))
		if i > 0:
			idx.remove_owner(i - 1)
	assert_lte(idx.seg_a.size(), 4, "memory stays bounded by what is live")
	var hit := idx.nearest(Vector2(45, 49))
	assert_eq(hit.owner, 49)
	assert_almost_eq(lerpf(idx.seg_ya[hit.segment], idx.seg_yb[hit.segment], hit.t), 2.5, 0.001)
