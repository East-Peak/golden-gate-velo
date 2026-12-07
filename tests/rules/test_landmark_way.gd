extends GutTest
## --landmarks=plain|modeled|generated, and what is shown when a way has no file.

func _spec(ways: Dictionary) -> LandmarkSpec:
	return LandmarkSpec.from_dict({"id": "x", "name": "X", "anchor": {"x": 0, "z": 0}, "base": "terrain", "base_y": 0, "points": {}, "ways": ways, "hides": {}})


func test_parse_takes_a_way_name_and_defaults_otherwise() -> void:
	assert_eq(LandmarkWay.parse("modeled"), "modeled")
	assert_eq(LandmarkWay.parse("generated"), "generated")
	assert_eq(LandmarkWay.parse("plain"), "plain")
	assert_eq(LandmarkWay.parse(null), Tuning.LANDMARK_WAY_DEFAULT)
	assert_eq(LandmarkWay.parse("bogus"), Tuning.LANDMARK_WAY_DEFAULT)


func test_a_way_with_a_file_is_shown() -> void:
	var r := LandmarkWay.resolve(_spec({"modeled": "m.glb"}), "modeled", func(_p: String) -> bool: return true)
	assert_eq(r.shown, "modeled")
	assert_false(r.fallback)


func test_a_way_without_a_file_falls_back_to_plain() -> void:
	var r := LandmarkWay.resolve(_spec({"modeled": "m.glb"}), "modeled", func(_p: String) -> bool: return false)
	assert_eq(r.shown, "plain")
	assert_true(r.fallback)
	assert_eq(r.unanswered, "")


func test_an_unanswered_way_falls_back_and_says_why() -> void:
	var r := LandmarkWay.resolve(_spec({"generated": {"unanswered": "no license"}}), "generated", func(_p: String) -> bool: return true)
	assert_eq(r.shown, "plain")
	assert_eq(r.unanswered, "no license")


func test_plain_is_always_plain() -> void:
	var r := LandmarkWay.resolve(_spec({}), "plain", func(_p: String) -> bool: return false)
	assert_eq(r.shown, "plain")
	assert_false(r.fallback)
