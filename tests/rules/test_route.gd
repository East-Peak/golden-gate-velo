extends GutTest

const TESTHILL := "res://data/testhill"


func _tiny() -> Route:
	var roads := [
		{"id": "a", "name": "A", "kind": "primary", "width_m": 6.0, "surface": "asphalt",
			"points": [[0, 0, 0], [100, 5, 0], [100, 10, 100]]},
		{"id": "b", "name": "B", "kind": "residential", "width_m": 4.0, "surface": "asphalt",
			"points": [[0, 0, 50], [50, 0, 50]]},
	]
	var route := {"name": "r", "length_m": 200.0, "climb_m": 10.0,
		"points": [[0, 0, 0], [100, 5, 0], [100, 10, 100]], "cum_dist": [0.0, 100.0, 200.0], "drops": []}
	var areas := [
		{"kind": "water", "polygon": [[200, 200], [300, 200], [300, 300], [200, 300]]},
		{"kind": "wood", "polygon": [[20, 20], [60, 20], [60, 40], [20, 40]]},
		{"kind": "parking", "polygon": [[120, 20], [140, 20], [140, 40], [120, 40]]},
	]
	return Route.from_data(roads, route, areas, Rect2(-50, -50, 400, 400))


func test_nearest_road_point_projects_onto_the_polyline() -> void:
	var hit := _tiny().nearest_road(40.0, 3.0)
	assert_not_null(hit)
	assert_eq(hit.road_id, "a")
	assert_almost_eq(hit.x, 40.0, 0.001)
	assert_almost_eq(hit.z, 0.0, 0.001)
	assert_almost_eq(hit.dist, 3.0, 0.001)
	assert_almost_eq(hit.y, 2.0, 0.001)
	assert_almost_eq(rad_to_deg(hit.heading), 90.0, 0.01)
	assert_almost_eq(hit.half_width, 3.0, 0.001)


func test_nearest_chooses_the_closer_of_two_roads() -> void:
	assert_eq(_tiny().nearest_road(20.0, 48.0).road_id, "b")


func test_nearest_respects_max_distance() -> void:
	assert_null(_tiny().nearest_road(500.0, 500.0, 50.0))
	assert_not_null(_tiny().nearest_road(500.0, 500.0))


func test_surface_on_road_edge_and_beyond() -> void:
	var r := _tiny()
	assert_eq(r.surface_at(40.0, 2.5), Surface.Kind.PAVED)
	assert_eq(r.surface_at(40.0, 3.5), Surface.Kind.GRASS)


func test_surface_in_areas() -> void:
	var r := _tiny()
	assert_eq(r.surface_at(250.0, 250.0), Surface.Kind.WATER)
	assert_eq(r.surface_at(40.0, 30.0), Surface.Kind.WOOD)
	assert_eq(r.surface_at(130.0, 30.0), Surface.Kind.PAVED)
	assert_eq(r.surface_at(-40.0, 120.0), Surface.Kind.GRASS)


func test_a_hole_in_an_area_is_not_that_area() -> void:
	var areas := [{"kind": "wood", "polygon": [[0, 0], [100, 0], [100, 100], [0, 100]],
		"holes": [[[40, 40], [60, 40], [60, 60], [40, 60]]]}]
	var r := Route.from_data([], {"points": [], "cum_dist": [], "drops": []}, areas, Rect2(-50, -50, 200, 200))
	assert_eq(r.area_kind_at(20.0, 20.0), Surface.Kind.WOOD)
	assert_eq(r.area_kind_at(50.0, 50.0), Surface.Kind.GRASS, "the clearing")


func test_route_progress_is_distance_along_the_route() -> void:
	var r := _tiny()
	assert_almost_eq(r.route_progress(50.0, 4.0), 50.0, 0.01)
	assert_almost_eq(r.route_progress(103.0, 60.0), 160.0, 0.01)


func test_point_and_heading_at_distance() -> void:
	var r := _tiny()
	var p := r.point_at(150.0)
	assert_almost_eq(p.x, 100.0, 0.001)
	assert_almost_eq(p.z, 50.0, 0.001)
	assert_almost_eq(rad_to_deg(r.heading_at(150.0)), 180.0, 0.01)


func test_testhill_loads_and_is_a_closed_loop() -> void:
	var r := Route.load_dir(TESTHILL)
	assert_not_null(r)
	assert_between(r.length(), 2000.0, 3000.0)
	assert_almost_eq(r.point_at(0.0).distance_to(r.point_at(r.length() - 0.01)), 0.0, 1.0)
	assert_eq(r.drops.size(), 4)


func test_testhill_route_points_are_paved_and_on_the_road() -> void:
	var r := Route.load_dir(TESTHILL)
	for d in range(0, int(r.length()), 40):
		var p := r.point_at(float(d))
		assert_eq(r.surface_at(p.x, p.z), Surface.Kind.PAVED, "at %d m" % d)


func test_lookup_stays_fast_on_the_testhill() -> void:
	var r := Route.load_dir(TESTHILL)
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		r.nearest_road(-500.0 + i * 0.5, 100.0 - i * 0.2)
		r.surface_at(i * 0.4 - 300.0, i * 0.3 - 200.0)
	assert_lt(Time.get_ticks_usec() - t0, 4000000, "4000 queries, about a millisecond each at worst on a loaded machine")


func _two_roads() -> Route:
	var roads := [
		{"id": "narrow", "name": "N", "kind": "path", "width_m": 3.0, "surface": "asphalt", "points": [[0, 0, 0], [100, 0, 0]]},
		{"id": "wide", "name": "W", "kind": "primary", "width_m": 10.0, "surface": "asphalt", "points": [[0, 0, 4], [100, 0, 4]]},
	]
	var route := {"name": "r", "length_m": 100.0, "climb_m": 0.0, "points": [[0, 0, 0], [100, 0, 0]], "cum_dist": [0.0, 100.0], "drops": []}
	return Route.from_data(roads, route, [], Rect2(-50, -50, 400, 400))


func test_a_point_inside_a_wider_but_farther_road_is_paved() -> void:
	var r := _two_roads()
	assert_eq(r.nearest_road(50.0, 1.8).road_id, "narrow", "the narrow centerline is nearer")
	assert_eq(r.surface_at(50.0, 1.8), Surface.Kind.PAVED, "but the point is inside the wide road (2.2 m away, half-width 5)")
	assert_eq(r.surface_at(50.0, 8.9), Surface.Kind.PAVED)
	assert_eq(r.surface_at(50.0, 9.5), Surface.Kind.GRASS)
	assert_eq(r.surface_at(50.0, -1.6), Surface.Kind.GRASS)


func test_road_edge_hit_is_the_road_whose_edge_is_nearest() -> void:
	var hit := _two_roads().road_edge_hit(50.0, 1.8)
	assert_eq(hit.road_id, "wide")
	assert_almost_eq(hit.dist - hit.half_width, -2.8, 0.001)
	assert_null(_two_roads().road_edge_hit(50.0, 60.0))


func test_presidio_point_on_a_wide_road_beside_a_narrow_one_is_paved() -> void:
	var r := Route.load_dir("res://data/presidio")
	assert_not_null(r)
	assert_eq(r.surface_at(348.192, -7.945), Surface.Kind.PAVED, "near Fisher Loop: was graded as grass")


## Twin Peaks: the start (1649, 5041) lies on a cycleway crossing Twin Peaks Boulevard; the nearest
## centerline was the cycleway's, so the rider faced across the street into the grass.
func test_a_start_on_a_path_across_a_street_faces_along_the_street() -> void:
	var roads := [
		{"id": "path", "name": "P", "kind": "cycleway", "width_m": 3.5, "surface": "asphalt", "points": [[50, 0, -20], [50, 0, 20]]},
		{"id": "street", "name": "S", "kind": "unclassified", "width_m": 6.6, "surface": "asphalt", "points": [[0, 0, 0.1], [100, 0, 0.1]]},
	]
	var route := {"name": "r", "length_m": 100.0, "climb_m": 0.0, "points": [[0, 0, 0], [100, 0, 0]], "cum_dist": [0.0, 100.0], "drops": []}
	var r := Route.from_data(roads, route, [], Rect2(-50, -50, 400, 400))
	var hit := r.start_hit(50.0, 0.0)
	assert_eq(hit.road_id, "street")
	assert_null(Route.from_data([], route, [], Rect2(-50, -50, 400, 400)).start_hit(50.0, 0.0), "no road: no hit")
