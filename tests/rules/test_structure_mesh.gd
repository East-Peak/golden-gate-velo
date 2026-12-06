extends GutTest
## Plain decks and tubes for bridge and tunnel roads.


func _road(level: String) -> Dictionary:
	return {"id": "r", "level": level, "width_m": 8.0, "points": [[0, 10, 0], [10, 12, 0], [20, 12, 0]]}


func _verts(arrays: Array) -> PackedVector3Array:
	return arrays[Mesh.ARRAY_VERTEX]


func test_a_deck_top_is_at_the_road_surface_across_its_width() -> void:
	var a := StructureMesh.build(_road("bridge"), 5.0)
	var top := 0
	for v in _verts(a):
		if is_equal_approx(v.y, 10.0 + 0.2 * v.x) or is_equal_approx(v.y, 12.0):
			top += 1
			assert_almost_eq(absf(v.z), 4.0, 0.001, "deck edges at half the width")
	assert_gt(top, 0)
	var lowest := INF
	for v in _verts(a):
		lowest = minf(lowest, v.y)
	assert_almost_eq(lowest, 10.0 - StructureMesh.DECK_DEPTH_M, 0.001)


func test_a_tube_reaches_the_clear_height_over_its_floor() -> void:
	var a := StructureMesh.build(_road("tunnel"), 5.0)
	var highest := -INF
	for v in _verts(a):
		highest = maxf(highest, v.y)
	assert_almost_eq(highest, 17.0, 0.001)
	assert_eq((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() % 3, 0)


func test_ground_roads_make_nothing_and_a_clip_keeps_its_own_segments() -> void:
	assert_eq(StructureMesh.build(_road("ground"), 5.0).size(), 0)
	var all := _verts(StructureMesh.build(_road("bridge"), 5.0)).size()
	var west := _verts(StructureMesh.build(_road("bridge"), 5.0, Rect2(-1, -10, 10, 20))).size()
	assert_eq(west * 2, all, "one of the two segments starts inside")
