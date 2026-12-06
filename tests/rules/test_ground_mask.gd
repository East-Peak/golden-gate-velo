extends GutTest

const C := GroundMask.Cover


## A 4 x 3 node cover grid: row 0 lawn, grass, scrub, wood; row 1 sand, paved, wetland, bare; row 2 plain, water, plain, lawn.
func _mask() -> GroundMask:
	var cover := PackedByteArray([C.LAWN, C.GRASS, C.SCRUB, C.WOOD, C.SAND, C.PAVED, C.WETLAND, C.BARE, C.PLAIN, C.WATER, C.PLAIN, C.LAWN])
	return GroundMask.new(Vector2(-6.0, -3.0), 3.0, 4, 3, cover)


func test_each_cover_is_found_where_it_lies() -> void:
	var m := _mask()
	var expected := [[C.LAWN, -6.0, -3.0], [C.GRASS, -3.0, -3.0], [C.SCRUB, 0.0, -3.0], [C.WOOD, 3.0, -3.0],
		[C.SAND, -6.0, 0.0], [C.PAVED, -3.0, 0.0], [C.WETLAND, 0.0, 0.0], [C.BARE, 3.0, 0.0],
		[C.PLAIN, -6.0, 3.0], [C.WATER, -3.0, 3.0]]
	for e in expected:
		assert_eq(m.cover_at(e[1], e[2]), e[0])


func test_the_shader_gets_the_codes_one_byte_per_node() -> void:
	var img := _mask().code_image()
	assert_eq(img.get_format(), Image.FORMAT_R8)
	assert_eq(img.get_width(), 4)
	assert_eq(img.get_height(), 3)
	assert_eq(roundi(img.get_pixel(1, 1).r * 255.0), C.PAVED)
	assert_eq(roundi(img.get_pixel(1, 2).r * 255.0), C.WATER)


func test_lookups_clamp_to_the_grid_and_round_to_the_nearest_node() -> void:
	var m := _mask()
	assert_eq(m.cover_at(-100.0, -100.0), C.LAWN)
	assert_eq(m.cover_at(4.4, 5.9), C.LAWN)
	assert_eq(m.cover_at(-2.6, -1.0), C.PAVED)


func test_a_wrong_sized_cover_is_plain_ground() -> void:
	var m := GroundMask.new(Vector2.ZERO, 3.0, 4, 3, PackedByteArray([C.LAWN]))
	assert_eq(m.cover_at(0.0, 0.0), C.PLAIN)


func test_a_place_without_a_cover_file_is_plain_ground() -> void:
	var m := GroundMask.load_dir("res://data/testhill", Vector2.ZERO, 3.0, 5, 5)
	assert_eq(m.cover_at(3.0, 3.0), C.PLAIN)


func test_the_presidio_cover_has_lawn_wood_sand_and_plain_ground() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/presidio/meta.json"))
	var g: Dictionary = meta.cover
	var m := GroundMask.load_dir("res://data/presidio", Vector2(g.x0, g.z0), g.spacing_m, g.cols, g.rows)
	assert_eq(g.spacing_m, meta.grid.spacing_m / 2.0, "the cover is twice as fine as the heights")
	var seen := {}
	for row in range(0, int(g.rows), 7):
		for col in range(0, int(g.cols), 7):
			seen[m.cover_at(g.x0 + col * g.spacing_m, g.z0 + row * g.spacing_m)] = true
	for c in [C.PLAIN, C.LAWN, C.WOOD, C.SAND, C.PAVED, C.WATER]:
		assert_true(seen.has(c), "cover %d present" % c)
