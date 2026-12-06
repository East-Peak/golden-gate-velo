extends GutTest


func _grid() -> TileGrid:
	return TileGrid.from_meta({"size_m": 100.0, "cells": 4, "spacing_m": 25.0, "x0": 0.0, "z0": 0.0, "cols": 3, "rows": 1, "present": [[0, 0], [1, 0], [2, 0]]})


func test_speed_cap_stops_exactly_at_the_margin() -> void:
	assert_almost_eq(EdgeStop.speed_cap(EdgeStop.MARGIN_M, 6.0), 0.0, 0.0001)
	assert_almost_eq(EdgeStop.speed_cap(EdgeStop.MARGIN_M + 12.0, 6.0), 12.0, 0.0001, "v = sqrt(2 a d)")
	assert_eq(EdgeStop.speed_cap(INF, 6.0), INF)


func test_distance_ahead_to_a_tile_that_is_not_ready() -> void:
	var ready := func(t: Vector2i) -> bool: return t.x < 2
	var d := EdgeStop.distance_to_unready(_grid(), ready, 150.0, 50.0, PI / 2.0, 120.0)
	assert_almost_eq(d, 50.0, EdgeStop.PROBE_M)
	assert_eq(EdgeStop.distance_to_unready(_grid(), ready, 150.0, 50.0, -PI / 2.0, 120.0), INF, "riding away from it")


func test_the_edge_of_the_grid_counts_as_not_ready() -> void:
	var ready := func(_t: Vector2i) -> bool: return true
	assert_almost_eq(EdgeStop.distance_to_unready(_grid(), ready, 280.0, 50.0, PI / 2.0, 100.0), 20.0, EdgeStop.PROBE_M)


func test_a_rider_already_on_unready_ground_is_stopped() -> void:
	var ready := func(t: Vector2i) -> bool: return t.x == 0
	assert_eq(EdgeStop.distance_to_unready(_grid(), ready, 150.0, 50.0, 0.0, 100.0), 0.0)


## A bike at 80 km/h braking only by the cap never passes the edge.
func test_a_capped_bike_never_crosses_into_an_unready_tile() -> void:
	var ready := func(t: Vector2i) -> bool: return t.x < 2
	var x := 100.0
	var v := 22.2
	for i in 600:
		var d := EdgeStop.distance_to_unready(_grid(), ready, x, 50.0, PI / 2.0, 80.0)
		v = minf(v, EdgeStop.speed_cap(d, 6.0))
		x += v / 60.0
	assert_lt(x, 200.0)
	assert_gt(x, 200.0 - EdgeStop.MARGIN_M - EdgeStop.PROBE_M - 1.0)
