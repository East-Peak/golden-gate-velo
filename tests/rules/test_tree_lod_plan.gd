extends GutTest

const NEAR := TreeLodPlan.Lod.NEAR
const MID := TreeLodPlan.Lod.MID
const FAR := TreeLodPlan.Lod.FAR


## Every tree/camera pair on a coarse grid, with the levels drawn for it.
func _sweep(callback: Callable) -> void:
	var cam := Vector2(13.0, -7.0)
	for i in range(-60, 61):
		for j in range(-60, 61):
			var tree := cam + Vector2(i, j) * 23.7
			callback.call(tree, cam, TreeLodPlan.lods_drawn(tree, cam))


func test_every_tree_inside_the_far_reach_is_drawn() -> void:
	var gaps := [0]
	_sweep(func(tree: Vector2, cam: Vector2, lods: Array) -> void:
		if tree.distance_to(cam) < TreeLodPlan.reach_m() and lods.is_empty():
			gaps[0] += 1)
	assert_eq(gaps[0], 0)


func test_near_and_mid_models_never_draw_together() -> void:
	var both := [0]
	_sweep(func(_t: Vector2, _c: Vector2, lods: Array) -> void:
		if lods.has(NEAR) and lods.has(MID):
			both[0] += 1)
	assert_eq(both[0], 0)


func test_the_mid_model_is_never_used_up_close() -> void:
	var closest := [INF]
	_sweep(func(tree: Vector2, cam: Vector2, lods: Array) -> void:
		if lods.has(MID):
			closest[0] = minf(closest[0], tree.distance_to(cam)))
	assert_gt(closest[0], 50.0)


func test_the_far_crown_is_never_used_up_close() -> void:
	var closest := [INF]
	_sweep(func(tree: Vector2, cam: Vector2, lods: Array) -> void:
		if lods.has(FAR):
			closest[0] = minf(closest[0], tree.distance_to(cam)))
	assert_gt(closest[0], 150.0)


func test_the_full_model_stays_close() -> void:
	var farthest := [0.0]
	_sweep(func(tree: Vector2, cam: Vector2, lods: Array) -> void:
		if lods.has(NEAR):
			farthest[0] = maxf(farthest[0], tree.distance_to(cam)))
	assert_lt(farthest[0], 260.0)


func test_tiles_are_keyed_by_floor() -> void:
	assert_eq(TreeLodPlan.tile_key(Vector2(-0.5, 124.9), TreeLodPlan.NEAR_TILE_M), Vector2i(-1, 0))
	assert_eq(TreeLodPlan.tile_center(Vector2i(-1, 0), TreeLodPlan.NEAR_TILE_M), Vector2(-62.5, 62.5))
