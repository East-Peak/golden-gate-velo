extends GutTest
## The way a hard-case ride follows: its roads in order, changing road only at a node the two share,
## from the vertex nearest the start to the vertex nearest the end, either way round.


func _road(id: String, pts: Array, joins: Array) -> Dictionary:
	return {"id": id, "width_m": 8.0, "points": pts, "joins": joins, "level": "ground", "rideable": true}


## a runs east along z 0 to x 100; b turns north there (shares node 7 at a's end); c leaves b at its
## middle (node 8) heading east again. d does not touch the others.
func _roads() -> Dictionary:
	return {
		"a": _road("a", [[0, 1, 0], [50, 2, 0], [100, 3, 0]], [[2, 7]]),
		"b": _road("b", [[100, 3, 0], [100, 4, -50], [100, 5, -100]], [[0, 7], [1, 8]]),
		"c": _road("c", [[100, 4, -50], [150, 6, -50], [200, 7, -50]], [[0, 8]]),
		"d": _road("d", [[500, 0, 500], [600, 0, 500]], []),
	}


func _xz(p: PackedVector3Array) -> Array:
	return Array(p).map(func(v: Vector3) -> Vector2: return Vector2(v.x, v.z))


func test_it_follows_the_roads_in_order_through_their_shared_nodes() -> void:
	var got := CasePath.build(_roads(), ["a", "b", "c"], Vector2(1, 2), Vector2(199, -49))
	assert_eq(got.problem, "")
	assert_eq(_xz(got.points), [Vector2(0, 0), Vector2(50, 0), Vector2(100, 0), Vector2(100, -50), Vector2(150, -50), Vector2(200, -50)])
	assert_eq(got.points[3].y, 4.0, "the riding surface's y comes along")


func test_the_other_way_round_is_the_same_way_reversed() -> void:
	var got := CasePath.build(_roads(), ["c", "b", "a"], Vector2(199, -49), Vector2(1, 2))
	assert_eq(_xz(got.points), [Vector2(200, -50), Vector2(150, -50), Vector2(100, -50), Vector2(100, 0), Vector2(50, 0), Vector2(0, 0)])


func test_it_starts_and_ends_at_the_nearest_vertices_not_the_road_ends() -> void:
	var got := CasePath.build(_roads(), ["b"], Vector2(101, 2), Vector2(99, -52))
	assert_eq(_xz(got.points), [Vector2(100, 0), Vector2(100, -50)])


func test_roads_that_share_no_node_are_a_problem_named_by_id() -> void:
	var got := CasePath.build(_roads(), ["a", "d"], Vector2(0, 0), Vector2(600, 500))
	assert_string_contains(got.problem, "a")
	assert_string_contains(got.problem, "d")


func test_a_road_that_is_not_loaded_is_a_problem() -> void:
	var got := CasePath.build(_roads(), ["a", "zz"], Vector2(0, 0), Vector2(600, 500))
	assert_string_contains(got.problem, "zz")


func test_it_says_how_far_the_way_runs_on_each_road() -> void:
	var got := CasePath.build(_roads(), ["a", "b", "c"], Vector2(1, 2), Vector2(199, -49))
	assert_eq(got.meters, [100.0, 50.0, 100.0])
	var touch := CasePath.build(_roads(), ["a", "b"], Vector2(99, 1), Vector2(100, -49))
	assert_eq(touch.meters, [0.0, 50.0], "a start on the node a road shares rides none of it")
