extends GutTest
## Plain decks for bridge roads; for tunnel roads the bore (its inside faces, up to the ceilings
## TunnelRoof gives) and a face at each mouth, nothing that could show above the ground.


func _road(level: String) -> Dictionary:
	return {"id": "r", "level": level, "width_m": 8.0, "points": [[0, 10, 0], [10, 12, 0], [20, 12, 0]]}


func _verts(arrays: Array) -> PackedVector3Array:
	return arrays[Mesh.ARRAY_VERTEX]


func test_a_deck_top_is_at_the_road_surface_across_its_width() -> void:
	var a := StructureMesh.build(_road("bridge"))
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


## A straight, level tunnel along x at floor y 10, and its ceilings 5 m up.
func _bore() -> Dictionary:
	return {"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [10, 10, 0], [20, 10, 0]]}


func _ceilings(at: float = 15.0) -> PackedFloat32Array:
	return PackedFloat32Array([at, at, at])


func test_the_bore_reaches_its_ceiling_and_only_the_mouth_faces_stand_a_roof_higher() -> void:
	var a := StructureMesh.build(_bore(), _ceilings())
	var v := _verts(a)
	for k in v.size():
		var at_mouth := is_equal_approx(v[k].x, 0.0) or is_equal_approx(v[k].x, 20.0)
		assert_lte(v[k].y, 15.0 + (TunnelCut.WALL_M if at_mouth else 0.0) + 0.0001)
	assert_eq((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() % 3, 0)


func test_every_face_of_the_bore_faces_into_it_and_the_mouth_faces_face_out_along_the_road() -> void:
	var a := StructureMesh.build(_bore(), _ceilings())
	var v := _verts(a)
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	for k in v.size():
		if absf(n[k].x) > 0.99:  # a mouth face
			assert_almost_eq(signf(n[k].x), -1.0 if v[k].x < 10.0 else 1.0, 0.0001)
		else:
			assert_gt(n[k].dot(Vector3(v[k].x, 12.5, 0.0) - v[k]), 0.0, "faces the middle of the bore")


## The bore is out of the sun: no shadow reaches inside it, so its faces carry no sunlight
## (vertex alpha 0, which the world's toon material reads as the sun's share); the mouth faces and
## a deck stand in daylight (alpha 1).
func test_the_bore_takes_no_sun_and_the_mouth_faces_and_decks_do() -> void:
	var a := StructureMesh.build(_bore(), _ceilings())
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var c: PackedColorArray = a[Mesh.ARRAY_COLOR]
	for k in n.size():
		assert_eq(c[k].a, 1.0 if absf(n[k].x) > 0.99 else 0.0, "mouth faces sunlit, bore faces not")
	for col: Color in StructureMesh.build(_road("bridge"))[Mesh.ARRAY_COLOR]:
		assert_eq(col.a, 1.0)


func test_a_step_up_to_the_ground_at_a_mouth_is_closed_by_a_sill_facing_into_the_bore() -> void:
	var a := StructureMesh.build(_bore(), _ceilings(), Rect2(), Vector2(0.0, 0.3))
	var v := _verts(a)
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var top := -INF
	for k in v.size():
		if is_equal_approx(v[k].x, 20.0) and n[k].x < -0.99:  # at the end mouth, facing back in
			top = maxf(top, v[k].y)
	assert_almost_eq(top, 10.3, 0.0001)


func test_under_thin_ground_nothing_of_the_tunnel_rises_above_the_ground() -> void:
	var h := PackedFloat32Array()
	h.resize(101 * 101)
	h.fill(13.5)
	var ground := HeightField.from_arrays(101, 101, 4.0, -200.0, -200.0, h)
	var a := StructureMesh.build(_bore(), TunnelRoof.ceilings(_bore(), ground, 5.0, 3.0))
	for p in _verts(a):
		assert_lte(p.y, 13.5 + 0.0001)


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


## Signed volume of a closed mesh (positive for Godot's clockwise front faces facing out).
func _volume(arrays: Array) -> float:
	var v := _verts(arrays)
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vol := 0.0
	for k in range(0, idx.size(), 3):
		vol -= v[idx[k]].dot(v[idx[k + 1]].cross(v[idx[k + 2]])) / 6.0
	return vol


func test_decks_are_closed_solids_and_bores_open_only_at_their_mouths_even_where_the_road_bends() -> void:
	var bent := {"id": "b", "width_m": 8.0, "points": [[0, 10, 0], [10, 10, 0], [20, 11, 10], [20, 12, 30]]}
	var deck := bent.duplicate()
	deck.level = "bridge"
	_assert_open_edges(StructureMesh.build(deck), 0, "deck")
	var bore := bent.duplicate()
	bore.level = "tunnel"
	_assert_open_edges(StructureMesh.build(bore, PackedFloat32Array([15.0, 15.0, 16.0, 17.0])), 8, "bore: the outer edges of its two mouth faces")


func _assert_open_edges(arrays: Array, expected: int, what: String) -> void:
	var edges := _directed_edges(arrays)
	var open := 0
	for edge: Array in edges:
		assert_eq(edges[edge], 1, what + ": no face doubled or flipped")
		if edges.get([edge[1], edge[0]], 0) != 1:
			open += 1
	assert_eq(open, expected, what + ": no gap or overlap anywhere, joints included")


func test_a_deck_is_as_deep_as_it_should_be() -> void:
	assert_almost_eq(_volume(StructureMesh.build(_road("bridge"))), 8.0 * StructureMesh.DECK_DEPTH_M * 20.0, 0.01)


func test_ground_roads_make_nothing_and_a_clip_keeps_its_own_segments() -> void:
	assert_eq(StructureMesh.build(_road("ground")).size(), 0)
	var all := _verts(StructureMesh.build(_road("bridge"))).size()
	var west := _verts(StructureMesh.build(_road("bridge"), PackedFloat32Array(), Rect2(-1, -10, 10, 20))).size()
	assert_gt(west, 0)
	assert_lt(west, all, "only the segment that starts inside")
