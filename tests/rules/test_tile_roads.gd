extends GutTest
## Which roads a tiled place holds: a road stays while any loaded tile holds it or the rider is on it.


func _r(id: String) -> Dictionary:
	return {"id": id}


func test_a_road_in_two_tiles_arrives_once_and_leaves_with_the_last() -> void:
	var tr := TileRoads.new()
	assert_eq(tr.add_tile(Vector2i(0, 0), [_r("a"), _r("b")]).map(func(r: Dictionary) -> String: return r.id), ["a", "b"])
	assert_eq(tr.add_tile(Vector2i(1, 0), [_r("b"), _r("c")]).map(func(r: Dictionary) -> String: return r.id), ["c"], "b is already here")
	assert_eq(tr.remove_tile(Vector2i(0, 0)), ["a"])
	assert_eq(tr.remove_tile(Vector2i(1, 0)), ["b", "c"])


func test_the_road_under_the_rider_stays_until_the_rider_leaves_it() -> void:
	var tr := TileRoads.new()
	tr.add_tile(Vector2i(0, 0), [_r("deck")])
	tr.hold("deck")
	assert_eq(tr.remove_tile(Vector2i(0, 0)), [])
	assert_eq(tr.hold(""), ["deck"], "let go with no tile holding it")


func test_holding_another_road_lets_go_of_the_last() -> void:
	var tr := TileRoads.new()
	tr.add_tile(Vector2i(0, 0), [_r("a"), _r("b")])
	tr.hold("a")
	tr.hold("b")
	assert_eq(tr.remove_tile(Vector2i(0, 0)), ["a"])
	assert_eq(tr.hold(""), ["b"])


func test_removing_a_tile_twice_is_harmless() -> void:
	var tr := TileRoads.new()
	tr.add_tile(Vector2i(0, 0), [_r("a")])
	tr.remove_tile(Vector2i(0, 0))
	assert_eq(tr.remove_tile(Vector2i(0, 0)), [])
