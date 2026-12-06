extends GutTest

const Fixture := preload("res://tests/tiles/tile_fixture.gd")


func _all_loaded(cols: int, rows: int) -> TiledHeightField:
	var m := Fixture.mosaic(cols, rows)
	var f := TiledHeightField.create(TileGrid.from_meta(Fixture.meta(cols, rows)))
	for tz in rows:
		for tx in cols:
			f.add_tile(Vector2i(tx, tz), Fixture.cut(m, tx, tz))
	return f


func _points(cols: int, rows: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var w := cols * Fixture.CELLS * Fixture.SPACING
	var h := rows * Fixture.CELLS * Fixture.SPACING
	for i in 300:
		out.append(Vector2(Fixture.X0 + rng.randf() * w, Fixture.Z0 + rng.randf() * h))
	for k in 13:  # along and on the tile edges and corners
		var s := k * Fixture.SPACING * 0.5
		out.append(Vector2(Fixture.X0 + Fixture.CELLS * Fixture.SPACING, Fixture.Z0 + s))
		out.append(Vector2(Fixture.X0 + s, Fixture.Z0 + Fixture.CELLS * Fixture.SPACING))
		out.append(Vector2(Fixture.X0 + Fixture.CELLS * Fixture.SPACING - 0.001, Fixture.Z0 + s))
	return out


func test_split_grid_heights_match_the_unsplit_mosaic() -> void:
	var m := Fixture.mosaic(3, 2)
	var f := _all_loaded(3, 2)
	for p in _points(3, 2):
		assert_almost_eq(f.height_at(p.x, p.y), m.height_at(p.x, p.y), 0.0001, "at %s" % p)


func test_split_grid_normals_and_grades_match_across_edges() -> void:
	var m := Fixture.mosaic(3, 2)
	var f := _all_loaded(3, 2)
	for p in _points(3, 2):
		assert_almost_eq(f.normal_at(p.x, p.y).distance_to(m.normal_at(p.x, p.y)), 0.0, 0.0001, "normal at %s" % p)
		for heading in [0.0, 1.1, PI / 2.0, 2.5, -2.0]:
			assert_almost_eq(f.grade_along(p.x, p.y, heading), m.grade_along(p.x, p.y, heading), 0.0001, "grade at %s" % p)


func test_a_shared_edge_reads_from_whichever_neighbor_is_loaded() -> void:
	var m := Fixture.mosaic(2, 1)
	var f := TiledHeightField.create(TileGrid.from_meta(Fixture.meta(2, 1)))
	f.add_tile(Vector2i(0, 0), Fixture.cut(m, 0, 0))
	var edge_x := Fixture.X0 + Fixture.CELLS * Fixture.SPACING
	assert_almost_eq(f.height_at(edge_x, Fixture.Z0 + 4.0), m.height_at(edge_x, Fixture.Z0 + 4.0), 0.0001)


func test_ground_is_known_only_on_loaded_tiles() -> void:
	var m := Fixture.mosaic(2, 1)
	var f := TiledHeightField.create(TileGrid.from_meta(Fixture.meta(2, 1)))
	f.add_tile(Vector2i(0, 0), Fixture.cut(m, 0, 0))
	assert_true(f.has_ground(Fixture.X0 + 1.0, Fixture.Z0 + 1.0))
	assert_false(f.has_ground(Fixture.X0 + 13.0, Fixture.Z0 + 1.0))
	assert_false(f.has_ground(Fixture.X0 - 1.0, Fixture.Z0 + 1.0), "off the grid")
	f.remove_tile(Vector2i(0, 0))
	assert_false(f.has_ground(Fixture.X0 + 1.0, Fixture.Z0 + 1.0))
	assert_eq(f.tile_count(), 0)


func test_an_unloaded_tile_reads_the_coarse_far_ground_when_there_is_one() -> void:
	var f := TiledHeightField.create(TileGrid.from_meta(Fixture.meta(2, 1)))
	assert_almost_eq(f.height_at(Fixture.X0 + 5.0, Fixture.Z0 + 5.0), 0.0, 0.0001, "no tile, no far layer: sea level")
	var coarse := HeightField.from_arrays(2, 2, 100.0, -200.0, -200.0, PackedFloat32Array([7.0, 7.0, 7.0, 7.0]))
	f.coarse = coarse
	assert_almost_eq(f.height_at(Fixture.X0 + 5.0, Fixture.Z0 + 5.0), 7.0, 0.0001)


func test_a_wrong_sized_tile_is_refused() -> void:
	var f := TiledHeightField.create(TileGrid.from_meta(Fixture.meta(1, 1)))
	assert_false(f.add_tile(Vector2i(0, 0), PackedFloat32Array([1.0, 2.0])))
	assert_false(f.has_ground(Fixture.X0 + 1.0, Fixture.Z0 + 1.0))
