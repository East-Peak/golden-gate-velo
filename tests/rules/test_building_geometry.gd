extends GutTest

const RECT := [[0, 0], [12, 0], [12, 9], [0, 9]]


func _build(footprint: Array, height: float) -> BuildingGeometry:
	var g := BuildingGeometry.new()
	g.add(footprint, height, 5.0, 3.0, Color(0.9, 0.85, 0.7), Color(0.6, 0.3, 0.2))
	return g


func test_small_rectangle_gets_walls_and_a_pitched_roof_above_the_wall_top() -> void:
	var g := _build(RECT, 9.0)
	assert_gt(g.walls.verts.size(), 0)
	assert_gt(g.roofs.verts.size(), 0)
	assert_gt(g.top_m, 6.0)


func test_walls_reach_below_the_base_by_the_skirt() -> void:
	var g := _build(RECT, 9.0)
	var low := INF
	for v in g.walls.verts:
		low = minf(low, v.y)
	assert_almost_eq(low, 5.0 - 3.0, 0.001, "drawn at true height: the base (5) less the skirt (3)")


func test_wall_uv_counts_whole_bays_along_each_wall() -> void:
	var g := _build(RECT, 9.0)
	for uv in g.walls.uvs:
		assert_almost_eq(uv.x, roundf(uv.x), 0.001)


func test_wall_uv2_carries_the_base_height() -> void:
	var g := _build(RECT, 9.0)
	assert_eq(g.walls.uv2s[0].x, 5.0)
	assert_eq(g.roofs.uv2s[0].x, 5.0)


func test_large_building_is_flat_with_a_parapet_above_the_roof() -> void:
	var big := [[0, 0], [60, 0], [60, 50], [0, 50]]
	var g := _build(big, 12.0)
	assert_almost_eq(g.top_m, 12.45, 0.001)
	for v in g.roofs.verts:
		assert_almost_eq(v.y, 5.0 + 12.0, 0.001)


func test_wall_normals_point_away_from_the_building() -> void:
	var g := _build(RECT, 9.0)
	var center := Vector3(6, 4, 4.5)
	for i in g.walls.verts.size():
		var out: Vector3 = g.walls.normals[i]
		var v: Vector3 = g.walls.verts[i]
		if absf(out.y) < 0.1:
			assert_gt(out.dot(Vector3(v.x - center.x, 0, v.z - center.z)), 0.0)


func test_collision_faces_are_the_walls_only() -> void:
	var g := _build(RECT, 9.0)
	assert_eq(g.wall_faces.size(), 4 * 6)


func test_degenerate_footprint_adds_nothing() -> void:
	var g := _build([[0, 0], [1, 1]], 9.0)
	assert_eq(g.walls.verts.size(), 0)
