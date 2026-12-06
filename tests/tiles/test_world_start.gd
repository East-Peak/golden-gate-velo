extends GutTest
## A tiled place whose start tile fails to load (here: tile (4, 3) has no roads.json) starts the
## ride on the nearest tile that does load, never on missing ground.

const DIR := "res://data/tiletest"
const WEST := Vector2(-1500.0, 500.0)  # inside tile (4, 3)


func _copy_tile(dir: String, t: Vector2i, leave_out: String) -> void:
	var folder := dir.path_join(TileGrid.folder(t))
	DirAccess.make_dir_recursive_absolute(folder)
	for f in ["height.bin", "cover.bin", "roads.json", "buildings.json", "trees.json"]:
		DirAccess.remove_absolute(folder.path_join(f))
		if f != leave_out:
			DirAccess.copy_absolute(DIR.path_join(TileGrid.folder(t)).path_join(f), folder.path_join(f))


func test_a_start_on_a_tile_that_fails_moves_to_one_that_loads() -> void:
	var dir := "user://broken_start"
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.copy_absolute(DIR + "/meta.json", dir + "/meta.json")
	_copy_tile(dir, Vector2i(4, 3), "roads.json")
	_copy_tile(dir, Vector2i(5, 2), "")
	var tuning := Tuning.new()
	tuning.tile_load_m = 150.0
	var world := WorldBuilder.new()
	add_child_autofree(world)
	assert_true(await world.build(dir, tuning, WEST))
	var start := world.route.start_point()
	assert_true(world.ground_ready(start.x, start.z), "the start is on ground that loaded")
	assert_eq(world.streamer.grid.tile_of(start.x, start.z), Vector2i(5, 2))
