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


func test_chunks_seen_from_far_away_drop_to_the_coarse_step() -> void:
	assert_eq(LodPlan.far_view_step(48, 48), 4)
	assert_eq(LodPlan.far_view_step(48, 30), 3)


func test_the_detailed_mesh_hands_over_beyond_the_shadow_and_marking_range() -> void:
	assert_gt(LodPlan.DETAIL_VIEW_END_M, 320.0)


func test_chunks_in_the_same_block_share_a_group() -> void:
	assert_eq(LodPlan.group_key(0, 0), LodPlan.group_key(LodPlan.GROUP_CHUNKS - 1, LodPlan.GROUP_CHUNKS - 1))
	assert_ne(LodPlan.group_key(LodPlan.GROUP_CHUNKS - 1, 0), LodPlan.group_key(LodPlan.GROUP_CHUNKS, 0))
	assert_ne(LodPlan.group_key(0, LodPlan.GROUP_CHUNKS - 1), LodPlan.group_key(0, LodPlan.GROUP_CHUNKS))


## A group is drawn by the distance to its center, so the coarse mesh can start as near as the
## detail range minus the group's half diagonal: it must stay beyond the lane markings, which lie
## on the true ground and would sink under a coarse mesh.
func test_the_coarse_group_never_starts_inside_the_marking_range() -> void:
	var half_diagonal := LodPlan.group_half_diagonal_m(48, 3.0)
	assert_gt(LodPlan.DETAIL_VIEW_END_M - half_diagonal, 320.0)
