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
	assert_almost_eq(highest, 17.0, 0.001, "its roof's top is where the ground is cut")
	assert_eq((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() % 3, 0)


## Each directed edge of the welded mesh, counted: a closed, consistently wound surface uses every
## edge once each way.
func _directed_edges(arrays: Array) -> Dictionary:
	var v := _verts(arrays)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var key := func(p: Vector3) -> Vector3i: return Vector3i(roundi(p.x * 1000.0), roundi(p.y * 1000.0), roundi(p.z * 1000.0))
	var out := {}
	for k in range(0, idx.size(), 3):
		for e in 3:
			var edge := [key.call(v[idx[k + e]]), key.call(v[idx[k + (e + 1) % 3]])]
			out[edge] = out.get(edge, 0) + 1
	return out


func _assert_closed(arrays: Array, what: String) -> void:
	var edges := _directed_edges(arrays)
	var open := 0
	for edge: Array in edges:
		if edges[edge] != 1 or edges.get([edge[1], edge[0]], 0) != 1:
			open += 1
	assert_eq(open, 0, what + ": no gap, overlap or flipped face anywhere, joints included")


## Signed volume of a closed mesh (positive for Godot's clockwise front faces facing out).
func _volume(arrays: Array) -> float:
	var v := _verts(arrays)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vol := 0.0
	for k in range(0, idx.size(), 3):
		vol -= v[idx[k]].dot(v[idx[k + 1]].cross(v[idx[k + 2]])) / 6.0
	return vol


func test_tubes_and_decks_are_closed_solids_even_where_the_road_bends() -> void:
	var bent := {"id": "b", "width_m": 8.0, "points": [[0, 10, 0], [10, 10, 0], [20, 11, 10], [20, 12, 30]]}
	for level in ["tunnel", "bridge"]:
		var r := bent.duplicate()
		r.level = level
		_assert_closed(StructureMesh.build(r, 5.0), level)


func test_a_tube_has_walls_of_real_thickness_facing_out() -> void:
	var w := TunnelCut.WALL_M
	var ring := 8.0 * (5.0 + w) - (8.0 - 2.0 * w) * (5.0 - w)
	assert_almost_eq(_volume(StructureMesh.build(_road("tunnel"), 5.0)), ring * 20.0, 0.01)
	assert_almost_eq(_volume(StructureMesh.build(_road("bridge"), 5.0)), 8.0 * StructureMesh.DECK_DEPTH_M * 20.0, 0.01)


func test_ground_roads_make_nothing_and_a_clip_keeps_its_own_segments() -> void:
	assert_eq(StructureMesh.build(_road("ground"), 5.0).size(), 0)
	var all := _verts(StructureMesh.build(_road("bridge"), 5.0)).size()
	var west := _verts(StructureMesh.build(_road("bridge"), 5.0, Rect2(-1, -10, 10, 20))).size()
	assert_gt(west, 0)
	assert_lt(west, all, "only the segment that starts inside")
