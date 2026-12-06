extends GutTest

const NEAR := TreeLodPlan.Lod.NEAR
const MID := TreeLodPlan.Lod.MID


## Every (kind, variant, lod) mesh that forest tiles can draw.
func _all_meshes() -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = [TreeModels.far_mesh()]
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			for lod in [NEAR, MID]:
				out.append(TreeModels.variant_mesh(kind, v, lod))
			out.append(TreeModels.far_mesh_for(kind, v))
	return out


func _tris(mesh: ArrayMesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


## The engine multiplies a MultiMesh instance color with the mesh's vertex color. Tree meshes keep
## their color in UV and the instance color is only a tint, so a vertex color here would square it
## and turn every shaded canopy and trunk black.
func test_instanced_tree_meshes_have_no_vertex_color() -> void:
	for mesh in _all_meshes():
		assert_null(mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR])


func test_tree_meshes_carry_their_color_in_uv() -> void:
	var arrays := TreeModels.mesh(TreeModels.Kind.CYPRESS, NEAR).surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert_eq(uv.size(), (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	assert_gt(uv[0].x + uv[0].y, 0.0)


## The outline hull grows each mesh along the smooth normals in CUSTOM0, one per vertex.
func test_every_tree_mesh_has_smooth_normals_for_the_outline() -> void:
	for mesh in _all_meshes():
		var arrays := mesh.surface_get_arrays(0)
		var n := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		assert_eq((arrays[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array).size(), n * 4)


## Near models are drawn by the hundred: real branch structure, but a few hundred to 1.5k triangles.
func test_near_models_stay_within_the_triangle_budget() -> void:
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			var tris := _tris(TreeModels.variant_mesh(kind, v, NEAR))
			assert_lt(tris, TreeModels.NEAR_MAX_TRIS + 1, "kind %d variant %d: %d" % [kind, v, tris])
			if kind != TreeModels.Kind.SHRUB:
				assert_gt(tris, 250, "kind %d variant %d is a blob, not a tree: %d" % [kind, v, tris])


## Mid models are drawn by the thousand: a few dozen triangles.
func test_mid_models_are_a_few_dozen_triangles() -> void:
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			assert_lt(_tris(TreeModels.variant_mesh(kind, v, MID)), TreeModels.MID_MAX_TRIS + 1)


## Instances are scaled to the measured height and crown width against the nominal size, so each
## model must really be that size, at every level of detail.
func test_each_model_is_built_at_its_nominal_size() -> void:
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			var size := TreeModels.nominal_size(kind, v)
			for lod in [NEAR, MID]:
				var box := TreeModels.variant_mesh(kind, v, lod).get_aabb()
				var label := "kind %d variant %d lod %d: %s vs %s" % [kind, v, lod, box.size, size]
				assert_almost_eq(box.end.y, size.y, size.y * 0.08, label)
				assert_almost_eq(maxf(box.size.x, box.size.z), size.x, size.x * 0.15, label)


## The far crown is stretched down to the crown base; the near model's foliage must start there too.
func test_foliage_starts_at_the_crown_base() -> void:
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			var arrays := TreeModels.variant_mesh(kind, v, NEAR).surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var flags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			var lowest := INF
			for i in verts.size():
				if flags[i].y > 0.5:
					lowest = minf(lowest, verts[i].y)
			var size := TreeModels.nominal_size(kind, v)
			assert_almost_eq(lowest / size.y, TreeModels.crown_base(kind, v), 0.08, "kind %d variant %d" % [kind, v])


## UV2.y tells foliage (1) from bark (0): the shader lets light through foliage only.
func test_trees_flag_foliage_and_bark() -> void:
	for kind in TreeModels.Kind.values():
		var flags: PackedVector2Array = TreeModels.mesh(kind, NEAR).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		var foliage := 0
		for f in flags:
			assert_true(f.y == 0.0 or f.y == 1.0)
			foliage += int(f.y)
		assert_gt(foliage, 0)
		if kind != TreeModels.Kind.SHRUB:
			assert_lt(foliage, flags.size(), "kind %d has no bark" % kind)


## Dark albedo went black in shade before; no tree color is that dark.
func test_no_tree_color_is_near_black() -> void:
	for mesh in _all_meshes():
		var arrays := mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i in uv.size():
			assert_gt(maxf(maxf(uv[i].x, uv[i].y), uv2[i].x), 0.14)


func test_the_variant_needing_the_least_stretch_is_chosen() -> void:
	var K := TreeModels.Kind
	assert_eq(TreeModels.variant_for(K.CYPRESS, 7.0, 4.0), 0, "a young cypress")
	assert_eq(TreeModels.variant_for(K.CYPRESS, 14.0, 17.0), 1, "an open-grown, wind-sheared cypress")
	assert_eq(TreeModels.variant_for(K.CYPRESS, 26.0, 12.0), 2, "a tall cypress in the planted stand")
	assert_eq(TreeModels.variant_for(K.CYPRESS, 26.0), 2, "height alone")
	assert_eq(TreeModels.variant_for(K.PINE, 8.0), 0)
	assert_eq(TreeModels.variant_for(K.EUCALYPTUS, 40.0, 12.0), TreeModels.VARIANTS[K.EUCALYPTUS].size() - 1)
	assert_eq(TreeModels.variant_for(K.SHRUB, 1.0, 1.0), 0)


func test_mesh_for_a_size_is_that_variants_mesh() -> void:
	var K := TreeModels.Kind
	assert_same(TreeModels.mesh_for(K.CYPRESS, MID, 7.0, 4.0), TreeModels.variant_mesh(K.CYPRESS, 0, MID))
	for kind in K.values():
		var v: int = TreeModels.DEFAULT_VARIANT[kind]
		assert_same(TreeModels.mesh(kind, NEAR), TreeModels.variant_mesh(kind, v, NEAR))


func test_instance_scale_stretches_the_nominal_size_to_the_measured_one() -> void:
	var K := TreeModels.Kind
	var v := TreeModels.variant_for(K.PINE, 30.0, 10.0)
	var size := TreeModels.nominal_size(K.PINE, v)
	var s := TreeModels.instance_scale(K.PINE, v, 30.0, 10.0)
	assert_almost_eq(s.x * size.x, 10.0, 0.001)
	assert_almost_eq(s.y * size.y, 30.0, 0.001)


## The far crown spans the measured crown width with its top at the measured height.
func test_far_scale_for_a_measured_tree() -> void:
	var K := TreeModels.Kind
	var s := TreeModels.far_scale_for(K.EUCALYPTUS, 36.0, 10.0)
	var box := TreeModels.far_mesh().get_aabb()
	assert_almost_eq(s.x * box.size.x, 10.0, 0.5)
	assert_almost_eq(s.y * box.end.y, 36.0, 0.5)
	var size := TreeModels.nominal_size(K.PINE, TreeModels.DEFAULT_VARIANT[K.PINE])
	assert_eq(TreeModels.far_scale(K.PINE, 1.1), TreeModels.far_scale_for(K.PINE, size.y * 1.1, size.x * 1.1))


## Each far crown starts where its variant's foliage does, so far stands of tall bare stems are
## not a wall of crowns down to the ground and young trees' crowns do not float.
func test_each_variant_has_a_far_crown_from_its_own_crown_base() -> void:
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			var box := TreeModels.far_mesh_for(kind, v).get_aabb()
			assert_almost_eq(box.position.y, TreeModels.crown_base(kind, v), 0.03, "kind %d variant %d" % [kind, v])
			assert_almost_eq(box.end.y, 1.0, 0.001)
			assert_almost_eq(maxf(box.size.x, box.size.z), 1.0, 0.001)
		assert_same(TreeModels.far_mesh_for(kind), TreeModels.far_mesh_for(kind, TreeModels.DEFAULT_VARIANT[kind]))
