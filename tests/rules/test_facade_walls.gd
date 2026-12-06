extends GutTest
## A street runs east-west along z = 0; buildings stand south of it (z > 0).

func _road_dist(p: Vector2) -> float:
	return absf(p.y) - 5.0  # a 10 m wide road on z = 0


func _box(x0: float, z0: float, x1: float, z1: float, reverse := false) -> PackedVector2Array:
	var pts := PackedVector2Array([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)])
	if reverse:
		pts.reverse()
	return pts


func test_the_wall_along_the_street_faces_it() -> void:
	var pts := _box(0, 8, 8, 30)  # front at z = 8: a 3 m sidewalk from the curb
	var edges := FacadeWalls.street_edges(pts, _road_dist)
	assert_eq(edges, PackedInt32Array([0]))


func test_winding_does_not_matter() -> void:
	var pts := _box(0, 8, 8, 30, true)
	var edges := FacadeWalls.street_edges(pts, _road_dist)
	assert_eq(edges.size(), 1)
	var i := edges[0]
	var a := pts[i]
	var b := pts[(i + 1) % pts.size()]
	assert_almost_eq(a.y, 8.0, 0.01)
	assert_almost_eq(b.y, 8.0, 0.01)


func test_a_building_set_far_back_has_no_street_wall() -> void:
	assert_eq(FacadeWalls.street_edges(_box(0, 30, 8, 50), _road_dist).size(), 0)


func test_a_corner_building_has_two_street_walls() -> void:
	var two := func(p: Vector2) -> float: return minf(absf(p.y) - 5.0, absf(p.x) - 5.0)
	var edges := FacadeWalls.street_edges(_box(8, 8, 20, 30), two)
	assert_eq(edges.size(), 2)


func test_tiny_jogs_in_the_outline_are_not_walls() -> void:
	var pts := PackedVector2Array([Vector2(0, 8), Vector2(4, 8), Vector2(4, 8.3), Vector2(8, 8.3), Vector2(8, 30), Vector2(0, 30)])
	var edges := FacadeWalls.street_edges(pts, _road_dist)
	assert_eq(edges, PackedInt32Array([0, 2]))


func test_outward_normal_points_away_from_the_inside() -> void:
	var pts := _box(0, 8, 8, 30)
	assert_almost_eq(FacadeWalls.outward(pts, 0).y, -1.0, 0.001)
	pts.reverse()
	assert_almost_eq(FacadeWalls.outward(pts, 2).y, -1.0, 0.001)
