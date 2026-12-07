extends GutTest
## The plain way's outlines for a landmark the built place no longer holds: extruded footprints at the anchor's base.

const DATA := {"outlines": [
	{"id": "a", "height_m": 100.0, "footprint": [[0, 0], [10, 0], [10, 10], [0, 10]]},
	{"id": "b", "height_m": 60.0, "footprint": [[20, 0], [30, 0], [30, 10], [20, 10]]}]}


func test_outlines_are_extruded_from_the_base_to_their_heights() -> void:
	var mi := LandmarkPlain.build(DATA, 255.0)
	var box := mi.get_aabb()
	assert_between(box.end.y, 355.0, 356.0, "the height plus a roof edge")
	assert_lt(box.position.y, 255.0, "a skirt below the base")
	assert_almost_eq(box.end.x, 30.0, 0.01)


func test_no_outlines_is_no_mesh() -> void:
	assert_null(LandmarkPlain.build({"outlines": []}, 0.0))
