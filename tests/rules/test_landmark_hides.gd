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


func _spec_with_generated_hides() -> LandmarkSpec:
	return LandmarkSpec.from_dict({"id": "a", "name": "a", "anchor": {"x": 0, "z": 0}, "base": "terrain", "base_y": 0, "points": {}, "ways": {},
		"hides": {"buildings": ["b1", "b2"], "ways": ["w1"], "generated": {"buildings": ["b1"], "ways": []}}})


func test_a_generated_way_hides_what_it_lists_and_the_modeled_way_what_the_file_lists() -> void:
	var modeled := LandmarkHides.for_shown([_spec_with_generated_hides()], {"a": "modeled"})
	assert_true(modeled.hides_building("b2"))
	assert_true(modeled.hides_way("w1"))
	var generated := LandmarkHides.for_shown([_spec_with_generated_hides()], {"a": "generated"})
	assert_true(generated.hides_building("b1"))
	assert_false(generated.hides_building("b2"), "the generated model does not replace this one")
	assert_false(generated.hides_way("w1"), "the generated model has no surface for this way: the map's own draws it")


func test_a_generated_way_with_no_hides_of_its_own_hides_what_the_modeled_way_does() -> void:
	var h := LandmarkHides.for_shown([_spec("a", ["b1"], ["w1"])], {"a": "generated"})
	assert_true(h.hides_building("b1"))
	assert_true(h.hides_way("w1"))


func test_with_the_generated_bridge_shown_every_slab_way_is_still_drawn_and_the_modeled_bridge_still_hides_them() -> void:
	var specs := LandmarkSpec.load_all("res://data/landmarks/landmarks.json")
	var generated := LandmarkHides.for_shown(specs, {"golden_gate_bridge": "generated"})
	var modeled := LandmarkHides.for_shown(specs, {"golden_gate_bridge": "modeled"})
	for id in ["537838948", "595194543", "368049578", "1267474226", "970229713"]:
		assert_false(generated.hides_way(id), "slab way %s stays drawn under the generated bridge" % id)
		assert_true(modeled.hides_way(id), "slab way %s is hidden under the modeled bridge" % id)


func test_the_generated_palace_hides_only_the_rotunda_it_replaced() -> void:
	var h := LandmarkHides.for_shown(LandmarkSpec.load_all("res://data/landmarks/landmarks.json"), {"palace_of_fine_arts": "generated"})
	assert_true(h.hides_building("201006.0000986"))
	assert_false(h.hides_building("201006.0006360"), "the colonnade is not in the generated model")
