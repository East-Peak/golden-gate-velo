extends GutTest


func test_chunks_near_the_route_get_full_detail() -> void:
	assert_eq(LodPlan.step_for(50.0, false), 1)


func test_chunks_with_a_main_road_stay_full_detail_even_far_from_the_route() -> void:
	assert_eq(LodPlan.step_for(2000.0, true), 1)


func test_far_chunks_without_roads_get_coarser() -> void:
	assert_eq(LodPlan.step_for(400.0, false), 2)
	assert_eq(LodPlan.step_for(2000.0, false), 4)


func test_step_must_divide_the_chunk_size() -> void:
	assert_eq(LodPlan.fit_step(4, 34, 48), 2)
	assert_eq(LodPlan.fit_step(4, 48, 48), 4)
	assert_eq(LodPlan.fit_step(2, 33, 48), 1)
