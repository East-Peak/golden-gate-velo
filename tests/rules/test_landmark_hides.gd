extends GutTest
## Hides apply only for a landmark drawn as a model; a plain or fallen-back landmark leaves the map as it is.

func _spec(id: String, buildings: Array, ways: Array) -> LandmarkSpec:
	return LandmarkSpec.from_dict({"id": id, "name": id, "anchor": {"x": 0, "z": 0}, "base": "terrain", "base_y": 0, "points": {}, "ways": {}, "hides": {"buildings": buildings, "ways": ways}})


func test_a_modeled_landmark_hides_its_buildings_and_ways() -> void:
	var h := LandmarkHides.for_shown([_spec("a", ["b1"], ["w1"])], {"a": "modeled"})
	assert_true(h.hides_building("b1"))
	assert_false(h.hides_building("b2"))
	assert_true(h.hides_way("w1.4"))
	assert_false(h.hides_way("w2"))


func test_a_plain_landmark_hides_nothing() -> void:
	var h := LandmarkHides.for_shown([_spec("a", ["b1"], ["w1"])], {"a": "plain"})
	assert_false(h.hides_building("b1"))
	assert_false(h.hides_way("w1"))


func test_each_landmark_follows_its_own_shown_way() -> void:
	var h := LandmarkHides.for_shown([_spec("a", ["b1"], []), _spec("b", ["b2"], [])], {"a": "plain", "b": "generated"})
	assert_false(h.hides_building("b1"))
	assert_true(h.hides_building("b2"))
