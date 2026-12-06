extends GutTest
## The streamer on the real fixture: tiles load around a focus, drop behind it, come back, and the
## ground, the roads and the far view stay consistent through it all, including a load that is
## still being read when its tile is dropped.

const DIR := "res://data/tiletest"
const WEST := Vector2(-1500.0, 500.0)  # inside tile (4, 3)
const EAST := Vector2(150.0, -900.0)  # inside tile (6, 1)

var _root: Node3D
var _streamer: TileStreamer
var _route: Route
var _hf: TiledHeightField
var _grid: TileGrid


func before_each() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/meta.json"))
	_grid = TileGrid.from_meta(meta.tiles)
	_hf = TiledHeightField.create(_grid)
	_route = Route.from_data([], {}, [], _grid.bounds())
	var tuning := Tuning.new()
	tuning.tile_load_m = 150.0
	tuning.tile_unload_margin_m = 50.0
	tuning.tile_lookahead_s = 0.0
	_root = Node3D.new()
	add_child_autofree(_root)
	var stretched := Node3D.new()
	var plain := Node3D.new()
	_root.add_child(stretched)
	_root.add_child(plain)
	_streamer = TileStreamer.new()
	_root.add_child(_streamer)
	_streamer.set_process(false)
	_streamer.setup(DIR, _grid, _hf, _route, null, tuning, stretched, plain, ImageTexture.new())


## The roads every ready tile holds, one per id.
func _expected_road_ids() -> Dictionary:
	var ids := {}
	for t in _streamer.book.tiles():
		if _streamer.is_ready(t):
			for r in JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(TileGrid.folder(t)).path_join("roads.json"))):
				ids[str(r.id)] = true
	return ids


func _route_ids() -> Dictionary:
	var ids := {}
	for r in _route.roads:
		ids[str(r.id)] = true
	return ids


func test_a_jump_loads_the_ground_and_roads_before_it_returns() -> void:
	await _streamer.load_now(WEST)
	assert_true(_streamer.ground_ready(WEST.x, WEST.y))
	assert_true(_hf.has_ground(WEST.x, WEST.y))
	assert_eq(_route_ids(), _expected_road_ids())
	assert_gt(_route.roads.size(), 0)


func test_tiles_left_behind_go_and_take_their_ground_and_roads() -> void:
	await _streamer.load_now(WEST)
	await _streamer.load_now(EAST)
	for i in 60:  # let the teardown finish
		_streamer.pump(50000)
	assert_false(_streamer.is_ready(Vector2i(4, 3)))
	assert_false(_hf.has_ground(WEST.x, WEST.y))
	assert_true(_hf.has_ground(EAST.x, EAST.y))
	assert_eq(_route_ids(), _expected_road_ids())
	assert_gt(_streamer.stats.unloaded, 0)


func test_a_tile_dropped_while_being_read_and_asked_for_again_loads_once() -> void:
	_streamer.focus = WEST
	_streamer.pump(0)  # requests the tile; no time to build
	assert_eq(_streamer.book.state(Vector2i(4, 3)), TileBook.State.LOADING)
	_streamer.focus = EAST
	_streamer.pump(0)  # dropped while the worker reads it
	assert_eq(_streamer.book.state(Vector2i(4, 3)), TileBook.State.NONE)
	await _streamer.load_now(WEST)  # asked for again; the first read arrives late and is refused
	await _streamer.load_now(WEST)
	assert_true(_streamer.is_ready(Vector2i(4, 3)))
	assert_eq(_route_ids(), _expected_road_ids())
	var ready := _streamer.book.tiles().filter(func(t: Vector2i) -> bool: return _streamer.is_ready(t))
	assert_eq(_streamer.stats.loaded, ready.size(), "every tile built once: the late read was thrown away")


func test_the_road_under_the_rider_stays_when_its_tiles_go() -> void:
	await _streamer.load_now(WEST)
	var held: String = _route.roads[0].id
	_streamer.hold_road(held)
	await _streamer.load_now(EAST)
	assert_true(_route.has_road(held), "still under the rider")
	_streamer.hold_road("")
	assert_eq(_route.has_road(held), _expected_road_ids().has(held))


func test_riding_back_and_forth_over_a_seam_keeps_both_tiles() -> void:
	var seam_x := _grid.x0 + 5 * _grid.size_m
	await _streamer.load_now(Vector2(seam_x - 20.0, 500.0))
	var loaded: int = _streamer.stats.loaded
	for x in [seam_x + 20.0, seam_x - 20.0, seam_x + 20.0, seam_x - 20.0]:
		await _streamer.load_now(Vector2(x, 500.0))
	assert_eq(_streamer.stats.unloaded, 0)
	assert_lte(_streamer.stats.loaded - loaded, 1, "at most the far side's tile, once")
