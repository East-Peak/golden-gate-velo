extends GutTest

const TESTHILL := "res://data/testhill"


## A 4x4 node grid, 10 m spacing, origin (-15,-15), height = 0.1*x + 0.05*z (a tilted plane).
func _plane() -> HeightField:
	var h := PackedFloat32Array()
	for r in 4:
		for c in 4:
			h.append(0.1 * (-15.0 + 10.0 * c) + 0.05 * (-15.0 + 10.0 * r))
	return HeightField.from_arrays(4, 4, 10.0, -15.0, -15.0, h)


## A bumpy 5x5 grid to catch interpolation that is only right on planes.
func _bumpy() -> HeightField:
	var h := PackedFloat32Array()
	for r in 5:
		for c in 5:
			h.append(float((r * 7 + c * 3) % 5) * 2.0)
	return HeightField.from_arrays(5, 5, 4.0, 0.0, 0.0, h)


func test_height_on_a_plane_is_exact() -> void:
	var f := _plane()
	assert_almost_eq(f.height_at(0.0, 0.0), 0.0, 0.0001)
	assert_almost_eq(f.height_at(7.3, -4.1), 0.73 - 0.205, 0.0001)


func test_height_at_nodes_is_the_stored_value() -> void:
	var f := _bumpy()
	for r in 5:
		for c in 5:
			assert_almost_eq(f.height_at(c * 4.0, r * 4.0), f.node_height(c, r), 0.0001)


func test_height_matches_the_documented_mesh_triangles() -> void:
	var f := _bumpy()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 200:
		var x := rng.randf_range(0.0, 15.99)
		var z := rng.randf_range(0.0, 15.99)
		var col := int(x / 4.0)
		var row := int(z / 4.0)
		var expected := _height_from_mesh_triangles(f, col, row, x, z)
		assert_almost_eq(f.height_at(x, z), expected, 0.0001, "at %f,%f" % [x, z])


func test_outside_the_grid_clamps_to_the_edge() -> void:
	var f := _bumpy()
	assert_almost_eq(f.height_at(-50.0, 8.0), f.height_at(0.0, 8.0), 0.0001)
	assert_almost_eq(f.height_at(500.0, 500.0), f.node_height(4, 4), 0.0001)


func test_contains_reports_the_grid_extent() -> void:
	var f := _bumpy()
	assert_true(f.contains(0.0, 0.0))
	assert_true(f.contains(16.0, 16.0))
	assert_false(f.contains(-0.1, 5.0))
	assert_false(f.contains(5.0, 16.1))


func test_normal_on_a_plane_leans_against_the_slope() -> void:
	var n := _plane().normal_at(0.0, 0.0)
	assert_almost_eq(n.length(), 1.0, 0.0001)
	assert_lt(n.x, 0.0)
	assert_lt(n.z, 0.0)
	assert_gt(n.y, 0.9)


func test_grade_along_heading_on_a_plane() -> void:
	var f := _plane()
	# heading 0 = north = -z, height falls 0.05 per meter going north (z decreasing)
	assert_almost_eq(f.grade_along(0.0, 0.0, 0.0), -0.05, 0.0005)
	# heading 90 deg = east = +x, rises 0.1 per meter
	assert_almost_eq(f.grade_along(0.0, 0.0, PI / 2.0), 0.1, 0.0005)
	# heading 180 = south = +z
	assert_almost_eq(f.grade_along(0.0, 0.0, PI), 0.05, 0.0005)


func test_testhill_loads_and_matches_meta() -> void:
	var f := HeightField.load_dir(TESTHILL)
	assert_not_null(f)
	assert_eq(f.cols, 401)
	assert_eq(f.rows, 401)
	assert_almost_eq(f.spacing, 3.0, 0.0001)
	assert_almost_eq(f.x0, -600.0, 0.0001)


func test_load_of_a_missing_folder_is_null() -> void:
	assert_null(HeightField.load_dir("res://data/nowhere"))


func test_road_centerline_sits_on_the_height_grid() -> void:
	var f := HeightField.load_dir(TESTHILL)
	var route: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TESTHILL + "/route.json"))
	for p in route.points:
		assert_almost_eq(f.height_at(p[0], p[2]), p[1], 0.35, "route point %s" % [p])


## Reference: barycentric on the triangles every consumer is told to use.
func _height_from_mesh_triangles(f: HeightField, col: int, row: int, x: float, z: float) -> float:
	var u := x / 4.0 - col
	var v := z / 4.0 - row
	var tri: Array = HeightField.CELL_TRIANGLES[0] if u >= v else HeightField.CELL_TRIANGLES[1]
	var p: Array[Vector3] = []
	for corner in tri:
		p.append(Vector3(corner.x, f.node_height(col + corner.x, row + corner.y), corner.y))
	# barycentric of (u, v) in the xz plane
	var d: Vector3 = p[1] - p[0]
	var e: Vector3 = p[2] - p[0]
	var det := d.x * e.z - e.x * d.z
	var a := ((u - p[0].x) * e.z - e.x * (v - p[0].z)) / det
	var b := (d.x * (v - p[0].z) - (u - p[0].x) * d.z) / det
	return p[0].y + a * d.y + b * e.y
