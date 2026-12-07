extends GutTest
## The world-level landmark nodes: one per landmark, drawn the asked way or plain, following the slider live.


func _spec(id: String, base: String, ways: Dictionary, extra: Dictionary = {}) -> Dictionary:
	return {"id": id, "name": id, "anchor": {"x": 100.0, "z": -200.0}, "base": base, "base_y": 10.0, "points": {}, "ways": ways, "hides": {"buildings": ["b1"], "ways": ["w1"]}}.merged(extra)


func _specs(way: String) -> Array[LandmarkSpec]:
	var m := {"modeled": "tests/fixtures/landmarks/multicolor.glb", "generated": {"unanswered": "no license"}}
	var plain := {"plain": "tests/fixtures/landmarks/sutro_plain.json"}
	return [LandmarkSpec.from_dict(_spec("terrain_one", "terrain", m)), LandmarkSpec.from_dict(_spec("datum_one", "datum", m)), LandmarkSpec.from_dict(_spec("plain_one", "terrain", m, plain))]


func _node(way: String, e: float = 1.2) -> Dictionary:
	var tuning := Tuning.new()
	tuning.terrain_exaggeration = e
	var lm := Landmarks.new()
	add_child_autofree(lm)
	lm.setup(_specs(way), way, tuning)
	return {"lm": lm, "tuning": tuning}


func test_one_node_per_landmark() -> void:
	var lm: Landmarks = _node("modeled").lm
	assert_not_null(lm.node_of("terrain_one"))
	assert_not_null(lm.node_of("datum_one"))
	assert_eq(lm.report("terrain_one").shown, "modeled")


func test_a_terrain_landmark_stands_on_the_stretched_ground() -> void:
	var lm: Landmarks = _node("modeled", 1.5).lm
	assert_eq(lm.node_of("terrain_one").position, Vector3(100.0, 15.0, -200.0))
	assert_eq(lm.node_of("terrain_one").scale, Vector3.ONE)


func test_a_datum_landmark_is_stretched_in_y() -> void:
	var lm: Landmarks = _node("modeled", 1.5).lm
	assert_eq(lm.node_of("datum_one").scale, Vector3(1.0, 1.5, 1.0))


func test_the_nodes_follow_the_slider_live() -> void:
	var made := _node("modeled", 1.0)
	var tuning: Tuning = made.tuning
	tuning.terrain_exaggeration = 1.3
	tuning.emit_changed()
	var lm: Landmarks = made.lm
	assert_almost_eq(lm.node_of("terrain_one").position.y, 13.0, 0.001)
	assert_almost_eq(lm.node_of("datum_one").scale.y, 1.3, 0.001)


func test_a_missing_model_falls_back_to_plain_and_is_reported_once() -> void:
	var lm: Landmarks = _node("generated").lm
	var r := lm.report("terrain_one")
	assert_eq(r.shown, "plain")
	assert_true(r.fallback)
	assert_eq(r.unanswered, "no license")
	assert_null(lm.node_of("terrain_one").find_child("*", true, false), "nothing is drawn for a landmark whose plain way is the tiles")


func test_the_plain_way_draws_the_plain_outlines_and_hides_nothing() -> void:
	var lm: Landmarks = _node("plain").lm
	assert_eq(lm.node_of("plain_one").find_children("*", "MeshInstance3D", true, false).size(), 1)
	assert_false(lm.hides().hides_building("b1"))


func test_a_modeled_landmark_hides_what_the_plain_way_draws() -> void:
	var lm: Landmarks = _node("modeled").lm
	assert_true(lm.hides().hides_building("b1"))
	assert_true(lm.hides().hides_way("w1"))
	var meshes := lm.node_of("plain_one").find_children("*", "MeshInstance3D", true, false)
	assert_gt(meshes.size(), 1, "the model's parts, not the outline mesh")
	assert_eq(lm.node_of("plain_one").find_children("plain_outlines", "", true, false).size(), 0)
