extends GutTest
## A route with no loop whose roads come and go with the tiles (a tiled place).


func _road(id: String, pts: Array, extra := {}) -> Dictionary:
	var r := {"id": id, "name": id, "kind": "residential", "width_m": 6.0, "points": pts, "level": "ground", "layer": 0, "rideable": true, "joins": []}
	r.merge(extra, true)
	return r


func _empty() -> Route:
	return Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))


func test_a_place_without_a_loop_says_so() -> void:
	var r := _empty()
	assert_false(r.has_loop())
	assert_eq(r.length(), 0.0)
	r.set_start(Vector3(5, 1, 7), 1.5)
	assert_eq(r.start_point(), Vector3(5, 1, 7))
	assert_almost_eq(r.start_heading(), 1.5, 0.0001)


func test_the_presidio_start_is_the_loop_start() -> void:
	var r := Route.load_dir("res://data/testhill")
	assert_true(r.has_loop())
	assert_eq(r.start_point(), r.point_at(0.0))
	assert_almost_eq(r.start_heading(), r.heading_at(0.0), 0.0001)


func test_roads_added_and_removed_by_id() -> void:
	var r := _empty()
	r.add_road(_road("a", [[0, 0, 0], [100, 0, 0]]))
	r.add_road(_road("b", [[0, 0, 50], [100, 0, 50]]))
	assert_eq(r.nearest_road(50, 3).road_id, "a")
	assert_true(r.has_road("a"))
	r.remove_road("a")
	assert_false(r.has_road("a"))
	assert_eq(r.nearest_road(50, 3).road_id, "b")
	assert_eq(r.roads.size(), 1)


func test_adding_a_road_twice_keeps_one_copy() -> void:
	var r := _empty()
	r.add_road(_road("a", [[0, 0, 0], [100, 0, 0]]))
	r.add_road(_road("a", [[0, 0, 0], [100, 0, 0]]))
	assert_eq(r.roads.size(), 1)
	r.remove_road("a")
	assert_null(r.nearest_road(50, 3))


func test_structures_are_not_ground_roads() -> void:
	var r := _empty()
	r.add_road(_road("deck", [[0, 30, 0], [100, 30, 0]], {"level": "bridge", "layer": 1}))
	r.add_road(_road("street", [[0, 0, 40], [100, 0, 40]]))
	assert_eq(r.nearest_road(50, 1).road_id, "street", "the bike on the ground never snaps to a deck")
	assert_ne(r.surface_at(50, 1), Surface.Kind.PAVED, "under a bridge is not its road")
	var s := r.structures_within(50, 1, 2.0)
	assert_eq(s.size(), 1)
	assert_eq(s[0].road_id, "deck")
	assert_almost_eq(s[0].y, 30.0, 0.001)
	assert_eq(s[0].level, "bridge")


func test_a_road_that_cannot_be_ridden_is_kept_for_drawing_only() -> void:
	var r := _empty()
	r.add_road(_road("fwy", [[0, 0, 0], [100, 0, 0]], {"kind": "motorway", "rideable": false}))
	assert_null(r.nearest_road(50, 1))
	assert_eq(r.structures_within(50, 1, 5.0).size(), 0)
	assert_eq(r.roads.size(), 1)
	assert_ne(r.surface_at(50, 1), Surface.Kind.PAVED)


func test_roads_meeting_at_a_node_are_listed_by_that_node() -> void:
	var r := _empty()
	r.add_road(_road("a", [[0, 0, 0], [100, 0, 0]], {"joins": [[1, 77]]}))
	r.add_road(_road("b", [[100, 0, 0], [200, 5, 0]], {"joins": [[0, 77]], "level": "bridge"}))
	assert_eq(r.roads_at_node(77), ["a", "b"])
	r.remove_road("a")
	assert_eq(r.roads_at_node(77), ["b"])
	assert_eq(r.road("b").level, "bridge")


func test_roads_without_the_new_fields_are_rideable_ground() -> void:
	var r := Route.from_data([{"id": "old", "kind": "residential", "width_m": 6.0, "points": [[0, 0, 0], [10, 0, 0]]}], {}, [], Rect2(-100, -100, 200, 200))
	assert_eq(r.nearest_road(5, 1).road_id, "old")
	assert_eq(r.nearest_road(5, 1).level, "ground")
