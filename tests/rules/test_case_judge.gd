extends GutTest
## Judging a hard-case ride against cases.json: the surfaces ridden against the expected road ids,
## and the rider's height at each lidar checkpoint.


func test_the_expected_roads_ridden_in_order_match_even_with_cross_streets_between() -> void:
	var got := CaseJudge.sequence(["a", "x", "b", "c"], ["a", "b", "c"], {})
	assert_true(got.ok)
	assert_eq(got.missing, [])


func test_a_road_ridden_out_of_order_is_missing() -> void:
	var got := CaseJudge.sequence(["b", "a", "c"], ["a", "b", "c"], {})
	assert_false(got.ok)
	assert_eq(got.missing, ["b"])


func test_a_structure_that_is_not_expected_fails_the_sequence() -> void:
	# riding Bush Street over the Stockton tunnel must never put the bike in the tunnel
	var got := CaseJudge.sequence(["bush", "tunnel", "bush"], ["bush"], {"tunnel": true})
	assert_false(got.ok)
	assert_eq(got.stray, ["tunnel"])


func test_a_checkpoint_passes_within_its_tolerance_widened_by_the_distance_to_a_vertex() -> void:
	var cp := {"x": 0.0, "z": 0.0, "y": 10.0, "tol_m": 0.75}
	assert_true(CaseJudge.checkpoint(cp, 10.7, 1.0, 0.0).ok)
	assert_false(CaseJudge.checkpoint(cp, 10.9, 1.0, 0.0).ok)
	assert_true(CaseJudge.checkpoint(cp, 10.9, 1.0, 5.0).ok, "0.04 m more per meter from a road vertex")


func test_a_tunnel_checkpoint_only_caps_the_height() -> void:
	var cp := {"x": 0.0, "z": 0.0, "y_max": 40.0}
	assert_true(CaseJudge.checkpoint(cp, 30.0, 1.0, 0.0).ok)
	assert_false(CaseJudge.checkpoint(cp, 40.5, 1.0, 0.0).ok)


func test_a_checkpoint_the_rider_never_came_near_fails() -> void:
	var cp := {"x": 0.0, "z": 0.0, "y": 10.0, "tol_m": 0.75}
	var got := CaseJudge.checkpoint(cp, 10.0, CaseJudge.MAX_APPROACH_M + 1.0, 0.0)
	assert_false(got.ok)
	assert_string_contains(got.text, "never")
