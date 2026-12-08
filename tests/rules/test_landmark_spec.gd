extends GutTest
## data/landmarks/landmarks.json: the real file holds the three landmarks with the numbers the contract names.

const FILE := "res://data/landmarks/landmarks.json"


func test_the_file_holds_the_three_landmarks() -> void:
	var specs := LandmarkSpec.load_all(FILE)
	var ids: Array = specs.map(func(s: LandmarkSpec) -> String: return s.id)
	assert_eq(ids, ["golden_gate_bridge", "palace_of_fine_arts", "sutro_tower"])


func test_bases_follow_the_contract() -> void:
	var by_id := {}
	for s in LandmarkSpec.load_all(FILE):
		by_id[s.id] = s
	assert_eq(by_id.golden_gate_bridge.base, "datum")
	assert_eq(by_id.golden_gate_bridge.base_y, 0.0)
	assert_eq(by_id.palace_of_fine_arts.base, "terrain")
	assert_between(by_id.palace_of_fine_arts.base_y, 1.0, 6.0)
	assert_between(by_id.sutro_tower.base_y, 240.0, 270.0)


func test_the_anchor_is_in_the_local_plane() -> void:
	var by_id := {}
	for s in LandmarkSpec.load_all(FILE):
		by_id[s.id] = s
	var sutro: LandmarkSpec = by_id.sutro_tower
	assert_between(sutro.anchor.x, 1100.0, 1200.0)
	assert_between(sutro.anchor.y, 4850.0, 4950.0)
	assert_eq(sutro.points.size(), 3)


func test_hides_name_the_palace_buildings_and_the_bridge_slab_ways() -> void:
	var by_id := {}
	for s in LandmarkSpec.load_all(FILE):
		by_id[s.id] = s
	assert_true(by_id.palace_of_fine_arts.hides_building("201006.0000986"))
	assert_false(by_id.palace_of_fine_arts.hides_building("201006.0000031"))
	assert_true(by_id.golden_gate_bridge.hides_way("537838948"))
	assert_true(by_id.golden_gate_bridge.hides_way("537838948.3"), "an id before any .k suffix")
	assert_false(by_id.golden_gate_bridge.hides_way("1560010118"))


func test_a_way_is_a_glb_path_or_unanswered() -> void:
	var s := LandmarkSpec.from_dict({"id": "x", "name": "X", "anchor": {"x": 0, "z": 0}, "base": "datum", "base_y": 0, "points": {},
		"ways": {"modeled": "game/landmarks/x/modeled.glb", "generated": {"unanswered": "no license"}}, "hides": {}})
	assert_eq(s.way_path("modeled"), "res://game/landmarks/x/modeled.glb")
	assert_eq(s.way_path("generated"), "")
	assert_eq(s.unanswered("generated"), "no license")
	assert_eq(s.unanswered("modeled"), "")


func test_points_beyond_a_distance_are_named() -> void:
	var s := LandmarkSpec.from_dict({"id": "x", "name": "X", "anchor": {"x": 0, "z": 0}, "base": "datum", "base_y": 0,
		"points": {"near": {"x": 100, "z": 0}, "far": {"x": 3000, "z": 0}}, "ways": {}, "hides": {}})
	assert_eq(s.points_beyond(Vector2.ZERO, 1500.0), ["far"])
	assert_eq(s.points_beyond(Vector2(3000, 0), 1500.0), ["near"])


func test_the_real_file_answers_the_generated_way_for_every_landmark_with_a_made_by_line() -> void:
	for s in LandmarkSpec.load_all(FILE):
		assert_eq(s.way_path("generated"), "res://game/landmarks/%s/generated.glb" % s.id)
		assert_true(ResourceLoader.exists(s.way_path("generated")), "%s: the generated model is committed" % s.id)
		assert_string_contains(s.made_by("generated"), "Direct3D-S2")
		assert_eq(s.made_by("modeled"), "", "only the generated way carries a made-by line")


func test_a_made_by_line_is_text_or_empty() -> void:
	var s := LandmarkSpec.from_dict({"id": "x", "name": "X", "anchor": {"x": 0, "z": 0}, "base": "datum", "base_y": 0, "points": {},
		"ways": {}, "made_by": {"generated": "a model on a GPU"}, "hides": {}})
	assert_eq(s.made_by("generated"), "a model on a GPU")
	assert_eq(s.made_by("plain"), "")
