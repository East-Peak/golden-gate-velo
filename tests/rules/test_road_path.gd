extends GutTest
## A square of roads with a diagonal shortcut: nodes 1 (0,0), 2 (100,0), 3 (100,100), 4 (0,100).


func _roads() -> Array:
	return [
		{"id": "s", "rideable": true, "points": [[0, 0, 0], [50, 0, 0], [100, 0, 0]], "joins": [[0, 1], [2, 2]]},
		{"id": "e", "rideable": true, "points": [[100, 0, 0], [100, 0, 100]], "joins": [[0, 2], [1, 3]]},
		{"id": "n", "rideable": true, "points": [[100, 0, 100], [0, 0, 100]], "joins": [[0, 3], [1, 4]]},
		{"id": "w", "rideable": true, "points": [[0, 0, 100], [0, 0, 0]], "joins": [[0, 4], [1, 1]]},
		{"id": "fwy", "rideable": false, "points": [[0, 0, 0], [100, 0, 100]], "joins": [[0, 1], [1, 3]]},
	]


func test_the_shortest_rideable_way_between_two_points() -> void:
	var path := RoadPath.find(_roads(), Vector2(2, 1), Vector2(98, 99))
	assert_gt(path.size(), 2)
	assert_almost_eq(RoadPath.length(path), 200.0, 0.01, "around the square: the freeway diagonal is not rideable")
	assert_eq(Vector2(path[0].x, path[0].z), Vector2(0, 0))
	assert_eq(Vector2(path[-1].x, path[-1].z), Vector2(100, 100))


func test_the_path_follows_the_road_points_in_order() -> void:
	var path := RoadPath.find(_roads(), Vector2(0, 0), Vector2(100, 0))
	assert_eq(path.size(), 3)
	assert_eq(path[1], Vector3(50, 0, 0))


func test_unreachable_gives_an_empty_path() -> void:
	var roads := _roads()
	roads.append({"id": "island", "rideable": true, "points": [[500, 0, 500], [600, 0, 500]], "joins": [[0, 9], [1, 10]]})
	assert_eq(RoadPath.find(roads, Vector2(0, 0), Vector2(600, 500)).size(), 0)
