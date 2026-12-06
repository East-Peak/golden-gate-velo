extends GutTest
## Tiles 100 m square, a 5 x 5 grid from (0, 0), all present unless a test says otherwise.


func _grid(present: Array = []) -> TileGrid:
	var p := present
	if p.is_empty():
		for z in 5:
			for x in 5:
				p.append([x, z])
	return TileGrid.from_meta({"size_m": 100.0, "cells": 4, "spacing_m": 25.0, "x0": 0.0, "z0": 0.0, "cols": 5, "rows": 5, "present": p})


func _plan() -> TileStreamPlan:
	return TileStreamPlan.new(40.0, 6.0, 40.0)  # load within 40 m, look 6 s ahead, unload past 80 m


func test_standing_still_wants_the_tiles_within_the_load_radius() -> void:
	var want := _plan().wanted(_grid(), Vector2(250.0, 250.0), Vector2.ZERO)
	assert_eq(want.size(), 1, "the middle of a 100 m tile is 50 m from every neighbor")
	var want2 := _plan().wanted(_grid(), Vector2(210.0, 250.0), Vector2.ZERO)
	assert_true(want2.has(Vector2i(2, 2)))
	assert_true(want2.has(Vector2i(1, 2)))
	assert_false(want2.has(Vector2i(3, 2)), "90 m away")


func test_the_tile_under_the_rider_comes_first_then_nearest() -> void:
	var want := _plan().wanted(_grid(), Vector2(210.0, 250.0), Vector2.ZERO)
	assert_eq(want[0], Vector2i(2, 2))
	assert_eq(want[1], Vector2i(1, 2))


func test_travel_pulls_in_tiles_ahead() -> void:
	var still := _plan().wanted(_grid(), Vector2(250.0, 250.0), Vector2.ZERO)
	var moving := _plan().wanted(_grid(), Vector2(250.0, 250.0), Vector2(22.0, 0.0))  # 80 km/h east
	assert_false(still.has(Vector2i(3, 2)))
	assert_true(moving.has(Vector2i(3, 2)))
	assert_true(moving.has(Vector2i(4, 2)), "132 m ahead reaches past the next tile")
	assert_false(moving.has(Vector2i(1, 2)), "nothing extra behind")


func test_absent_tiles_are_never_wanted() -> void:
	var want := _plan().wanted(_grid([[2, 2], [1, 2]]), Vector2(210.0, 250.0), Vector2(-30.0, 0.0))
	assert_eq(want.size(), 2)


func test_unload_only_past_the_hysteresis_radius() -> void:
	var loaded: Array[Vector2i] = [Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2)]
	var plan := _plan()
	assert_eq(plan.to_unload(_grid(), Vector2(250.0, 250.0), Vector2.ZERO, loaded), [Vector2i(0, 2)] as Array[Vector2i], "tile 0 is 150 m away")
	assert_eq(plan.to_unload(_grid(), Vector2(175.0, 250.0), Vector2.ZERO, loaded).size(), 0, "75 m: inside the hysteresis band")


func test_a_tile_ahead_is_kept_even_if_far_from_the_rider() -> void:
	var loaded: Array[Vector2i] = [Vector2i(4, 2)]
	assert_eq(_plan().to_unload(_grid(), Vector2(250.0, 250.0), Vector2(30.0, 0.0), loaded).size(), 0)


func test_no_tile_is_both_wanted_and_unloaded_for_any_position() -> void:
	var plan := _plan()
	var g := _grid()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 200:
		var p := Vector2(rng.randf_range(-50.0, 550.0), rng.randf_range(-50.0, 550.0))
		var v := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 25.0)
		var want := plan.wanted(g, p, v)
		for t in plan.to_unload(g, p, v, want):
			fail_test("%s wanted and unloaded at %s" % [t, p])
	pass_test("checked")


func test_reversing_across_a_seam_keeps_both_tiles() -> void:
	var plan := _plan()
	var g := _grid()
	var loaded: Array[Vector2i] = []
	for x in [190.0, 205.0, 215.0, 205.0, 190.0, 205.0]:  # back and forth over the x = 200 seam
		var v := Vector2(10.0 if x < 210.0 else -10.0, 0.0)
		for t in plan.wanted(g, Vector2(x, 250.0), v):
			if not loaded.has(t):
				loaded.append(t)
		var gone := plan.to_unload(g, Vector2(x, 250.0), v, loaded)
		assert_false(gone.has(Vector2i(1, 2)) or gone.has(Vector2i(2, 2)), "at %f" % x)
		for t in gone:
			loaded.erase(t)
