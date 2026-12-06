extends GutTest

const Fixture := preload("res://tests/tiles/tile_fixture.gd")


func _grid() -> TileGrid:
	return TileGrid.from_meta({"size_m": 768.0, "cells": 256, "spacing_m": 3.0, "x0": -1000.0, "z0": -500.0, "cols": 3, "rows": 2, "present": [[0, 0], [1, 0], [2, 1]]})


func test_reads_the_contract_fields() -> void:
	var g := _grid()
	assert_eq(g.cells, 256)
	assert_almost_eq(g.size_m, 768.0, 0.001)
	assert_eq(g.cols, 3)
	assert_eq(g.rows, 2)


func test_tile_of_a_point_counts_from_the_grid_origin() -> void:
	var g := _grid()
	assert_eq(g.tile_of(-1000.0, -500.0), Vector2i(0, 0))
	assert_eq(g.tile_of(-232.1, -500.0), Vector2i(0, 0))
	assert_eq(g.tile_of(-231.9, 300.0), Vector2i(1, 1))
	assert_eq(g.tile_of(-1001.0, -501.0), Vector2i(-1, -1))


func test_rect_and_origin_of_a_tile() -> void:
	var g := _grid()
	assert_eq(g.origin(Vector2i(2, 1)), Vector2(536.0, 268.0))
	assert_eq(g.rect(Vector2i(1, 0)), Rect2(-232.0, -500.0, 768.0, 768.0))


func test_only_listed_tiles_are_present() -> void:
	var g := _grid()
	assert_true(g.is_present(Vector2i(0, 0)))
	assert_true(g.is_present(Vector2i(2, 1)))
	assert_false(g.is_present(Vector2i(1, 1)))
	assert_false(g.is_present(Vector2i(5, 0)))
	assert_eq(g.present().size(), 3)


func test_distance_to_a_tile_is_zero_inside_and_grows_outside() -> void:
	var g := _grid()
	assert_almost_eq(g.distance_to(Vector2(-900.0, -400.0), Vector2i(0, 0)), 0.0, 0.001)
	assert_almost_eq(g.distance_to(Vector2(-900.0, -400.0), Vector2i(1, 0)), 668.0, 0.001)
	assert_almost_eq(g.distance_to(Vector2(-1003.0, -504.0), Vector2i(0, 0)), 5.0, 0.001)


func test_bounds_cover_every_column_and_row() -> void:
	assert_eq(_grid().bounds(), Rect2(-1000.0, -500.0, 2304.0, 1536.0))


func test_folder_name_of_a_tile() -> void:
	assert_eq(TileGrid.folder(Vector2i(3, 12)), "tiles/3_12")


func test_fixture_meta_lists_every_tile_when_none_given() -> void:
	assert_eq(TileGrid.from_meta(Fixture.meta(2, 3)).present().size(), 6)
