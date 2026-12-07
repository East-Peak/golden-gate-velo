extends GutTest
## The bridge model's `roadway` mesh against the road: after placement at any exaggeration, the deck's top
## surface lies on the road's displayed height. The stand-in model has a flat deck 68 m above the water.

const STANDIN := "res://tests/fixtures/landmarks/standin_bridge.glb"
const BRIDGE_GLB := "res://game/landmarks/golden_gate_bridge/modeled.glb"
const CASES := "res://data/sfcases"
const SPEC := {"id": "golden_gate_bridge", "name": "B", "anchor": {"x": -1046.0, "z": -1611.0}, "base": "datum", "base_y": 0, "points": {}, "ways": {}, "hides": {}}


func _placed(path: String, e: float) -> Node3D:
	var root: Node3D = (load(path) as PackedScene).instantiate()
	root.transform = LandmarkPlacement.transform_for(LandmarkSpec.from_dict(SPEC), e)
	add_child_autofree(root)
	return root


func _road_along_the_standin() -> Array:
	var pts := []
	for k in range(-340, 40, 10):
		pts.append(Vector3(-1046.0, 68.0, -1611.0 + k))
	return pts


func test_the_standin_deck_lies_on_the_road_at_each_exaggeration() -> void:
	for e in [1.0, 1.2, 1.5]:
		var r := LandmarkDeck.compare(_placed(STANDIN, e), _road_along_the_standin(), e)
		assert_gt(r.sampled, 30, "road points over the deck at %s" % e)
		assert_lt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M, "deck against road at %s" % e)


func test_a_deck_off_the_road_is_caught() -> void:
	var high := _road_along_the_standin().map(func(p: Vector3) -> Vector3: return p + Vector3(0, 1.0, 0))
	var r := LandmarkDeck.compare(_placed(STANDIN, 1.2), high, 1.2)
	assert_gt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M)


func test_the_real_bridge_deck_lies_on_the_roads_in_the_cases_data() -> void:
	if not ResourceLoader.exists(BRIDGE_GLB):
		pass_test("SKIPPED, no bridge model yet (%s): this test runs when it exists" % BRIDGE_GLB)
		gut.p("SKIPPED test_the_real_bridge_deck...: no bridge model yet")
		return
	var spec := LandmarkSpec.load_all("res://data/landmarks/landmarks.json")[0]
	var points := []
	for f in DirAccess.get_directories_at(CASES.path_join("tiles")):
		var roads: Variant = JSON.parse_string(FileAccess.get_file_as_string(CASES.path_join("tiles").path_join(f).path_join("roads.json")))
		for r: Dictionary in roads:
			if r.level == "bridge" and r.kind == "motorway" and spec.hides_way(str(r.id)):
				for p in r.points:
					points.append(Vector3(p[0], p[1], p[2]))
	assert_gt(points.size(), 100, "the bridge's roads are in the cases data")
	for e in [1.0, 1.2, 1.5]:
		var root: Node3D = (load(BRIDGE_GLB) as PackedScene).instantiate()
		root.transform = LandmarkPlacement.transform_for(spec, e)
		add_child_autofree(root)
		var r := LandmarkDeck.compare(root, points, e)
		assert_gt(r.sampled, 100)
		assert_lt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M, "at %s" % e)
