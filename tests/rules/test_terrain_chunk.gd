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
