extends GutTest

const PRESIDIO := "res://data/presidio"


func _data() -> Dictionary:
	return {
		"kinds": ["cypress", "pine", "eucalyptus", "oak", "street"],
		"sources": ["lidar+shape", "sf_street_tree"],
		"species": ["Platanus x hispanica"],
		"columns": ["x", "z", "height_m", "crown_m", "kind", "source", "species"],
		"trees": [[10.5, -20.0, 24.0, 15.0, 0, 0, -1], [3.0, 4.0, 6.0, 3.6, 4, 1, 0]],
	}


func test_reads_every_tree_with_its_measured_size_kind_and_source() -> void:
	var t := TreeList.from_dict(_data())
	assert_eq(t.size(), 2)
	assert_eq(t.position(0), Vector2(10.5, -20.0))
	assert_eq(t.height_m[0], 24.0)
	assert_almost_eq(t.crown_m[1], 3.6, 0.0001)
	assert_eq(t.kind_name(0), "cypress")
	assert_eq(t.kind_name(1), "street")
	assert_eq(t.source_name(1), "sf_street_tree")
	assert_eq(t.species_name(1), "Platanus x hispanica")
	assert_eq(t.species_name(0), "")


func test_data_kinds_map_to_tree_models_and_a_missing_model_falls_back_to_the_street_tree() -> void:
	assert_eq(Forest.model_kind("cypress"), TreeModels.Kind.CYPRESS)
	assert_eq(Forest.model_kind("eucalyptus"), TreeModels.Kind.EUCALYPTUS)
	assert_eq(Forest.model_kind("street"), TreeModels.Kind.STREET)
	var oak := Forest.model_kind("oak")
	assert_true(oak == TreeModels.Kind.STREET or TreeModels.Kind.has("OAK"), "oak until there is an oak model")


func test_middle_distance_folds_small_variant_groups_into_the_kinds_largest_in_the_tile() -> void:
	var C := TreeModels.Kind.CYPRESS
	var P := TreeModels.Kind.PINE
	var big := range(30)
	var near := {
		Vector4i(0, 0, C, 2): big, Vector4i(0, 0, C, 0): [100, 101, 102],
		Vector4i(0, 0, P, 0): [200, 201], Vector4i(1, 0, C, 0): [300],
	}
	var mid: Dictionary = Forest.mid_groups(near)
	assert_eq(mid.size(), 3, "one cypress layer and one pine layer in tile (0,0), one in tile (1,0)")
	assert_eq(mid[Vector4i(0, 0, C, 2)].size(), 33)
	assert_eq(mid[Vector4i(0, 0, P, 0)], [200, 201], "a kind's only group stays as it is")
	assert_eq(mid[Vector4i(1, 0, C, 0)], [300])


func test_a_missing_file_is_an_empty_list() -> void:
	var t := TreeList.load_dir("res://data/no_such_place")
	assert_eq(t.size(), 0)


func test_the_presidio_trees_are_real_and_sized_like_trees() -> void:
	var t := TreeList.load_dir(PRESIDIO)
	assert_gt(t.size(), 5000)
	for i in range(0, t.size(), 97):
		assert_between(t.height_m[i], 2.0, 66.0)
		assert_between(t.crown_m[i], 1.0, 90.0)
		assert_true(t.source_name(i).begins_with("lidar") or t.source_name(i) == "sf_street_tree", t.source_name(i))
