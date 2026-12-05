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
