extends GutTest
## What covers the ground in a tiled place, from each loaded tile's cover codes (1.5 m nodes, twice
## as fine as the heights): the bike's surface off the road, and water for the respawn check.

const TileFixture := preload("res://tests/tiles/tile_fixture.gd")


## A 2 by 1 place of 12 m tiles; tile (0, 0) has cover 9 nodes per side, all grass except water in
## its north-west quarter and sand along its south edge.
func _cover() -> TiledCover:
	var grid := TileGrid.from_meta(TileFixture.meta(2, 1))
	var c := TiledCover.new(grid)
	var n := 2 * grid.cells + 1
	var codes := PackedByteArray()
	for row in n:
		for col in n:
			codes.append(GroundMask.Cover.WATER if row < 4 and col < 4 else (GroundMask.Cover.SAND if row == n - 1 else GroundMask.Cover.GRASS))
	c.add_tile(Vector2i(0, 0), codes)
	return c


func test_the_codes_become_what_the_wheels_are_on() -> void:
	assert_eq(Surface.from_cover(GroundMask.Cover.WATER), Surface.Kind.WATER)
	assert_eq(Surface.from_cover(GroundMask.Cover.SAND), Surface.Kind.SAND)
	assert_eq(Surface.from_cover(GroundMask.Cover.PAVED), Surface.Kind.PAVED)
	assert_eq(Surface.from_cover(GroundMask.Cover.WOOD), Surface.Kind.WOOD)
	assert_eq(Surface.from_cover(GroundMask.Cover.LAWN), Surface.Kind.GRASS)
	assert_eq(Surface.from_cover(GroundMask.Cover.PLAIN), Surface.Kind.GRASS)


func test_a_loaded_tile_answers_from_its_codes() -> void:
	var c := _cover()
	assert_eq(c.kind_at(TileFixture.X0 + 1.0, TileFixture.Z0 + 1.0), Surface.Kind.WATER)
	assert_eq(c.kind_at(TileFixture.X0 + 8.0, TileFixture.Z0 + 6.0), Surface.Kind.GRASS)
	assert_eq(c.kind_at(TileFixture.X0 + 6.0, TileFixture.Z0 + 11.9), Surface.Kind.SAND)


func test_ground_whose_tile_is_not_loaded_or_was_dropped_is_plain_grass() -> void:
	var c := _cover()
	assert_eq(c.kind_at(TileFixture.X0 + 13.0, TileFixture.Z0 + 1.0), Surface.Kind.GRASS)
	c.remove_tile(Vector2i(0, 0))
	assert_eq(c.kind_at(TileFixture.X0 + 1.0, TileFixture.Z0 + 1.0), Surface.Kind.GRASS)


func test_a_route_with_tiled_cover_reads_it_off_the_road_and_paves_the_road() -> void:
	var grid := TileGrid.from_meta(TileFixture.meta(2, 1))
	var r := Route.from_data([], {}, [], grid.bounds())
	r.cover = _cover()
	assert_eq(r.surface_at(TileFixture.X0 + 1.0, TileFixture.Z0 + 1.0), Surface.Kind.WATER)
	r.add_road({"id": "a", "width_m": 4.0, "points": [[TileFixture.X0, 0, TileFixture.Z0 + 1.0], [TileFixture.X0 + 12.0, 0, TileFixture.Z0 + 1.0]]})
	assert_eq(r.surface_at(TileFixture.X0 + 1.0, TileFixture.Z0 + 1.0), Surface.Kind.PAVED)
