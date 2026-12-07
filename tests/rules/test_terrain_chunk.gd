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


## The top surface's area in the xz plane (skirt walls have none) and its triangles' xz extent.
func _top_area(arrays: Array) -> float:
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var area := 0.0
	for k in range(0, idx.size(), 3):
		var a := Vector2(v[idx[k]].x, v[idx[k]].z)
		var b := Vector2(v[idx[k + 1]].x, v[idx[k + 1]].z)
		var c := Vector2(v[idx[k + 2]].x, v[idx[k + 2]].z)
		area += absf((b - a).cross(c - a)) * 0.5
	return area


func test_the_ground_is_cut_along_the_line_where_the_cut_begins_not_at_whole_cells() -> void:
	var m := Fixture.mosaic(1, 1)
	var line := Fixture.X0 + 4.5  # halfway across the second column of cells
	var margin := func(x: float, _z: float, _y: float) -> Vector3: return Vector3(x - line, -1.0, -1.0)
	var cut := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1, margin)
	var idx: PackedInt32Array = cut[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = cut[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = cut[Mesh.ARRAY_NORMAL]
	for k in idx.size():
		assert_gt(verts[idx[k]].x, line - 0.0001, "nothing drawn on the cut side")
	var side := Fixture.CELLS * Fixture.SPACING
	assert_almost_eq(_top_area(cut), (side - 4.5) * side, 0.001, "everything on the kept side is still drawn")
	assert_eq(normals.size(), verts.size())
	var on_line := 0
	for k in idx.size():
		var v := verts[idx[k]]
		var below := m.height_at(v.x, v.z) - v.y
		if absf(v.x - line) < 0.0001 and below < 1.0:  # a new top vertex on the cut line (not the skirt)
			on_line += 1
			assert_almost_eq(below, 0.0, 0.05, "on the ground")
	assert_gt(on_line, 0)


func test_the_cut_follows_its_wall_even_where_the_ground_is_only_just_under_its_roof() -> void:
	var m := Fixture.mosaic(1, 1)
	var line := Fixture.X0 + 4.5
	var margin := func(x: float, _z: float, _y: float) -> Vector3: return Vector3(x - line, -0.1, -5.0)
	var cut := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1, margin)
	var side := Fixture.CELLS * Fixture.SPACING
	assert_almost_eq(_top_area(cut), (side - 4.5) * side, 0.001, "the wall line, not a blend of the wall and the roof")


func test_nothing_is_cut_where_the_margin_is_positive_everywhere() -> void:
	var m := Fixture.mosaic(1, 1)
	var all := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1)
	var none := TerrainChunk.build_arrays(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1, func(_x: float, _z: float, _y: float) -> Vector3: return Vector3(1.0, -1.0, -1.0))
	assert_eq(none[Mesh.ARRAY_INDEX], all[Mesh.ARRAY_INDEX])
	assert_eq(TerrainChunk.build_mesh(m, 0, 0, Fixture.CELLS, Fixture.CELLS, 1).get_surface_count(), 1)


## A chunk far from the origin holds no stray vertex at the origin: the mesh's bounds are what the
## view ranges measure from, so one would hide the near detail and show the coarse ground up close.
func test_a_chunks_bounds_are_its_own_ground_and_skirt_only() -> void:
	var hf := HeightField.from_arrays(9, 9, 3.0, 5000.0, 1000.0, PackedFloat32Array(range(81).map(func(_i: int) -> float: return 30.0)))
	for step in [1, 4]:
		var arrays := TerrainChunk.build_arrays(hf, 0, 0, 8, 8, step)
		var box := AABB(Vector3(5000.0, 30.0 - TerrainChunk.SKIRT_M, 1000.0), Vector3(24.0, TerrainChunk.SKIRT_M, 24.0))
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			assert_true(box.grow(0.001).has_point(v), "vertex %s inside the chunk (step %d)" % [v, step])
