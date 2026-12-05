extends GutTest


## The engine multiplies a MultiMesh instance color with the mesh's vertex color. Tree meshes keep
## their color in UV and the instance color is only a tint, so a vertex color here would square it
## and turn every shaded canopy and trunk black.
func test_instanced_tree_meshes_have_no_vertex_color() -> void:
	var meshes: Array[ArrayMesh] = [TreeModels.far_mesh()]
	for kind in TreeModels.Kind.values():
		for lod in [TreeLodPlan.Lod.NEAR, TreeLodPlan.Lod.MID]:
			meshes.append(TreeModels.mesh(kind, lod))
	for mesh in meshes:
		var arrays := mesh.surface_get_arrays(0)
		assert_null(arrays[Mesh.ARRAY_COLOR])


func test_tree_meshes_carry_their_color_in_uv() -> void:
	var arrays := TreeModels.mesh(TreeModels.Kind.CYPRESS, TreeLodPlan.Lod.NEAR).surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert_eq(uv.size(), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	assert_gt(uv[0].x + uv[0].y, 0.0)
