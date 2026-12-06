extends GutTest


func test_a_tile_goes_loading_then_building_then_ready() -> void:
	var book := TileBook.new()
	var gen := book.request(Vector2i(1, 2))
	assert_eq(book.state(Vector2i(1, 2)), TileBook.State.LOADING)
	assert_true(book.arrived(Vector2i(1, 2), gen, true))
	assert_eq(book.state(Vector2i(1, 2)), TileBook.State.BUILDING)
	assert_false(book.is_ready(Vector2i(1, 2)))
	assert_true(book.built(Vector2i(1, 2), gen))
	assert_true(book.is_ready(Vector2i(1, 2)))


func test_asking_again_does_not_restart_a_load() -> void:
	var book := TileBook.new()
	var gen := book.request(Vector2i(0, 0))
	assert_eq(book.request(Vector2i(0, 0)), gen)
	assert_eq(book.loading_count(), 1)


func test_a_failed_read_is_recorded_and_not_ready() -> void:
	var book := TileBook.new()
	var gen := book.request(Vector2i(0, 0))
	assert_true(book.arrived(Vector2i(0, 0), gen, false))
	assert_eq(book.state(Vector2i(0, 0)), TileBook.State.FAILED)
	assert_false(book.is_ready(Vector2i(0, 0)))


func test_a_load_that_arrives_after_its_tile_was_dropped_is_thrown_away() -> void:
	var book := TileBook.new()
	var gen := book.request(Vector2i(3, 3))
	book.unload(Vector2i(3, 3))
	assert_false(book.arrived(Vector2i(3, 3), gen, true))
	assert_eq(book.state(Vector2i(3, 3)), TileBook.State.NONE)


func test_after_unload_and_reload_only_the_newest_load_counts() -> void:
	var book := TileBook.new()
	var old := book.request(Vector2i(3, 3))
	book.unload(Vector2i(3, 3))
	var fresh := book.request(Vector2i(3, 3))
	assert_ne(old, fresh)
	assert_false(book.arrived(Vector2i(3, 3), old, true), "the late first load")
	assert_eq(book.state(Vector2i(3, 3)), TileBook.State.LOADING)
	assert_true(book.arrived(Vector2i(3, 3), fresh, true))
	assert_false(book.built(Vector2i(3, 3), old))
	assert_true(book.built(Vector2i(3, 3), fresh))
	assert_true(book.is_ready(Vector2i(3, 3)))


func test_loaded_lists_every_tile_in_any_state() -> void:
	var book := TileBook.new()
	book.request(Vector2i(0, 0))
	var g := book.request(Vector2i(1, 0))
	book.arrived(Vector2i(1, 0), g, true)
	assert_eq(book.tiles().size(), 2)
	assert_eq(book.loading_count(), 1)
