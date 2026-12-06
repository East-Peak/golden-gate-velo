extends GutTest


func _quad(origin: Vector3) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([origin, origin + Vector3.RIGHT, origin + Vector3.BACK, origin + Vector3(1, 0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 3, 0, 3, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func test_merging_keeps_every_vertex_and_triangle() -> void:
	var merged := TerrainChunk.merge([_quad(Vector3.ZERO), _quad(Vector3(5, 0, 0)), _quad(Vector3(0, 0, 5))])
	var arrays := merged.surface_get_arrays(0)
	assert_eq((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 12)
	assert_eq((arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size(), 12)
	assert_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 18)
	assert_eq(merged.get_surface_count(), 1)


func test_merged_triangles_point_at_their_own_chunks_vertices() -> void:
	var merged := TerrainChunk.merge([_quad(Vector3.ZERO), _quad(Vector3(5, 0, 0))])
	var arrays := merged.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for k in range(6, 12):
		assert_gte(verts[indices[k]].x, 5.0, "second chunk's triangles use its own vertices")
	for k in range(0, 6):
		assert_lte(verts[indices[k]].x, 1.0)


const Fixture := preload("res://tests/tiles/tile_fixture.gd")


## Tile (tx, tz) of a cols x rows mosaic, padded from the neighbors that are given.
func _patch(m: HeightField, cols: int, rows: int, tx: int, tz: int, pad: int, missing: Array = []) -> HeightField:
	var tiles := {}
	for z in rows:
		for x in cols:
			if not missing.has(Vector2i(x, z)):
				tiles[Vector2i(x, z)] = Fixture.cut(m, x, z)
	return TilePatch.build(TileGrid.from_meta(Fixture.meta(cols, rows)), Vector2i(tx, tz), tiles, pad)


func test_a_tile_patch_carries_the_neighbors_nodes_as_a_border() -> void:
	var m := Fixture.mosaic(3, 3)
	var p := _patch(m, 3, 3, 1, 1, 2)
	assert_eq(p.cols, Fixture.CELLS + 5)
	assert_almost_eq(p.x0, Fixture.X0 + (Fixture.CELLS - 2) * Fixture.SPACING, 0.0001)
	for r in p.rows:
		for c in p.cols:
			assert_almost_eq(p.node_height(c, r), m.node_height(Fixture.CELLS - 2 + c, Fixture.CELLS - 2 + r), 0.0001)


func test_a_missing_neighbor_repeats_the_tiles_own_edge() -> void:
	var m := Fixture.mosaic(2, 1)
	var p := _patch(m, 2, 1, 0, 0, 2, [Vector2i(1, 0)])
	var edge_col := 2 + Fixture.CELLS
	for r in p.rows:
		assert_almost_eq(p.node_height(edge_col + 1, r), p.node_height(edge_col, r), 0.0001)


## A tile's terrain chunk, meshed from its padded patch, is the same mesh (positions and normals)
## as that block of the unsplit grid: no crease or crack at any tile edge, at every detail step.
func test_split_tile_meshes_match_the_unsplit_grid_at_every_step() -> void:
	var m := Fixture.mosaic(3, 3)
	for t: Vector2i in [Vector2i(1, 1), Vector2i(0, 0), Vector2i(2, 1)]:
		var p := _patch(m, 3, 3, t.x, t.y, TilePatch.PAD)
		for step in [1, 2, 4]:
			var a := TerrainChunk.build_arrays(p, TilePatch.PAD, TilePatch.PAD, Fixture.CELLS, Fixture.CELLS, step)
			var b := TerrainChunk.build_arrays(m, t.x * Fixture.CELLS, t.y * Fixture.CELLS, Fixture.CELLS, Fixture.CELLS, step)
			var va: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var vb: PackedVector3Array = b[Mesh.ARRAY_VERTEX]
			var na: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var nb: PackedVector3Array = b[Mesh.ARRAY_NORMAL]
			assert_eq(va.size(), vb.size())
			for k in va.size():
				assert_almost_eq(va[k].distance_to(vb[k]), 0.0, 0.0001, "tile %s step %d vertex %d" % [t, step, k])
				assert_almost_eq(na[k].distance_to(nb[k]), 0.0, 0.0001, "tile %s step %d normal %d" % [t, step, k])


func test_cut_triangles_are_left_out_of_the_chunk() -> void:
	var m := Fixture.mosaic(1, 1)
	var all := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1)
	var hide_west := func(x: float, _z: float, _y: float) -> bool: return x < Fixture.X0 + 1.0
	var cut := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1, hide_west)
	var n_all := (all[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	var idx: PackedInt32Array = cut[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = cut[Mesh.ARRAY_VERTEX]
	assert_eq(idx.size(), n_all - (Fixture.CELLS * 2 + 12) * 3, "the west column of cells and the skirt under it are gone")
	for k in idx.size():
		assert_gt(verts[idx[k]].x, Fixture.X0 + 1.0)
	assert_eq(TerrainChunk.build_mesh(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1).get_surface_count(), 1)
