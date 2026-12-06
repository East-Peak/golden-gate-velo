extends GutTest


func test_resample_spaces_points_evenly_along_a_bend() -> void:
	var pts := [[0, 0, 0], [10, 0, 0], [10, 0, 10]]
	var out := RoadMarkings.resample(pts, 2.0)
	for i in out.size() - 1:
		assert_almost_eq(out[i].distance_to(out[i + 1]), 2.0, 0.05)
	assert_almost_eq(out[out.size() - 1].distance_to(Vector2(10, 10)), 0.0, 2.0)


func test_resample_keeps_the_start() -> void:
	assert_eq(RoadMarkings.resample([[3, 0, 4], [3, 0, 14]], 2.0)[0], Vector2(3, 4))


func test_service_roads_and_paths_get_no_markings() -> void:
	var hf := HeightField.from_arrays(3, 3, 100.0, 0.0, 0.0, PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var roads := [
		{"kind": "service", "width_m": 8.0, "points": [[0, 0, 50], [100, 0, 50], [200, 0, 50]]},
		{"kind": "footway", "width_m": 2.0, "points": [[0, 0, 20], [100, 0, 20], [200, 0, 20]]},
	]
	assert_eq(RoadMarkings.build(roads, hf).size(), 0)


func test_tertiary_road_gets_a_double_center_line() -> void:
	var hf := HeightField.from_arrays(3, 3, 100.0, 0.0, 0.0, PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var roads := [{"kind": "tertiary", "width_m": 8.0, "points": [[0, 0, 50], [100, 0, 50], [200, 0, 50]]}]
	var tiles := RoadMarkings.build(roads, hf)
	assert_gt(tiles.size(), 0)
	var mesh: ArrayMesh = tiles.values()[0]
	assert_gt(mesh.get_surface_count(), 0)


func test_double_yellow_is_two_ten_centimeter_lines_ten_centimeters_apart() -> void:
	var hf := HeightField.from_arrays(3, 3, 100.0, 0.0, 0.0, PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var roads := [{"kind": "tertiary", "width_m": 8.0, "points": [[0, 0, 50], [100, 0, 50], [200, 0, 50]]}]
	var mesh: ArrayMesh = RoadMarkings.build(roads, hf).values()[0]
	var offsets := {}
	for v: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		offsets[snappedf(absf(v.z - 50.0), 0.001)] = true
	assert_eq_deep(offsets.keys(), [0.05, 0.15])


func _vert_count(groups: Dictionary) -> int:
	var n := 0
	for k in groups:
		n += (groups[k][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n


## Two tiles each draw the paint whose segments start inside them: together exactly the whole road.
func test_clipped_halves_add_up_to_the_whole_road() -> void:
	var hf := HeightField.from_arrays(3, 3, 100.0, 0.0, 0.0, PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var roads := [{"kind": "tertiary", "width_m": 8.0, "points": [[0, 0, 50], [100, 0, 50], [200, 0, 50]]}]
	var whole := _vert_count(RoadMarkings.build_arrays(roads, hf))
	var west := _vert_count(RoadMarkings.build_arrays(roads, hf, Rect2(0, 0, 100, 200)))
	var east := _vert_count(RoadMarkings.build_arrays(roads, hf, Rect2(100, 0, 100, 200)))
	assert_gt(west, 0)
	assert_gt(east, 0)
	assert_eq(west + east, whole)


func test_bridges_and_tunnels_get_no_ground_paint() -> void:
	var hf := HeightField.from_arrays(3, 3, 100.0, 0.0, 0.0, PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var roads := [{"kind": "tertiary", "level": "bridge", "width_m": 8.0, "points": [[0, 9, 50], [100, 9, 50], [200, 9, 50]]}]
	assert_eq(RoadMarkings.build_arrays(roads, hf).size(), 0)
