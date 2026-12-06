extends GutTest

const C := GroundMask.Cover


## A 4 x 3 node cover grid: row 0 lawn, grass, scrub, wood; row 1 sand, paved, wetland, bare; row 2 plain, water, plain, lawn.
func _mask() -> GroundMask:
	var cover := PackedByteArray([C.LAWN, C.GRASS, C.SCRUB, C.WOOD, C.SAND, C.PAVED, C.WETLAND, C.BARE, C.PLAIN, C.WATER, C.PLAIN, C.LAWN])
	return GroundMask.new(Vector2(-6.0, -3.0), 3.0, 4, 3, cover)


func test_each_cover_lands_in_its_own_channel() -> void:
	var m := _mask()
	var expected := [[C.LAWN, -6.0, -3.0], [C.GRASS, -3.0, -3.0], [C.SCRUB, 0.0, -3.0], [C.WOOD, 3.0, -3.0],
		[C.SAND, -6.0, 0.0], [C.PAVED, -3.0, 0.0], [C.WETLAND, 0.0, 0.0], [C.BARE, 3.0, 0.0]]
	for e in expected:
		assert_eq(m.cover_at(e[1], e[2]), e[0])
	var a := m.images()[0]
	var b := m.images()[1]
	assert_eq(a.get_pixel(0, 0), Color(1, 0, 0, 0), "lawn: first image, red")
	assert_eq(a.get_pixel(3, 0), Color(0, 0, 0, 1), "wood: first image, alpha")
	assert_eq(b.get_pixel(1, 1), Color(0, 1, 0, 0), "paved: second image, green")
	assert_eq(b.get_pixel(3, 1), Color(0, 0, 0, 1), "bare: second image, alpha")


func test_plain_paints_nothing_and_inland_water_has_its_own_image() -> void:
	var imgs := _mask().images()
	assert_eq(imgs.size(), 3)
	for img in imgs:
		assert_eq(img.get_pixel(0, 2).r, 0.0, "plain")
	assert_eq(imgs[0].get_pixel(1, 2), Color(0, 0, 0, 0))
	assert_eq(imgs[1].get_pixel(1, 2), Color(0, 0, 0, 0))
	assert_eq(imgs[2].get_pixel(1, 2).r, 1.0, "water: third image, red")
	assert_eq(imgs[2].get_pixel(0, 0).r, 0.0, "lawn is not water")


func test_lookups_clamp_to_the_grid_and_round_to_the_nearest_node() -> void:
	var m := _mask()
	assert_eq(m.cover_at(-100.0, -100.0), C.LAWN)
	assert_eq(m.cover_at(4.4, 5.9), C.LAWN)
	assert_eq(m.cover_at(-2.6, -1.0), C.PAVED)


func test_images_match_the_grid_size() -> void:
	for img in _mask().images():
		assert_eq(img.get_width(), 4)
		assert_eq(img.get_height(), 3)


func test_a_wrong_sized_cover_is_plain_ground() -> void:
	var m := GroundMask.new(Vector2.ZERO, 3.0, 4, 3, PackedByteArray([C.LAWN]))
	assert_eq(m.cover_at(0.0, 0.0), C.PLAIN)


func test_a_place_without_a_cover_file_is_plain_ground() -> void:
	var m := GroundMask.load_dir("res://data/testhill", Vector2.ZERO, 3.0, 5, 5)
	assert_eq(m.cover_at(3.0, 3.0), C.PLAIN)


func test_the_presidio_cover_has_lawn_wood_sand_and_plain_ground() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/presidio/meta.json"))
	var g: Dictionary = meta.grid
	var m := GroundMask.load_dir("res://data/presidio", Vector2(g.x0, g.z0), g.spacing_m, g.cols, g.rows)
	var seen := {}
	for row in range(0, int(g.rows), 7):
		for col in range(0, int(g.cols), 7):
			seen[m.cover_at(g.x0 + col * g.spacing_m, g.z0 + row * g.spacing_m)] = true
	for c in [C.PLAIN, C.LAWN, C.WOOD, C.SAND, C.PAVED]:
		assert_true(seen.has(c), "cover %d present" % c)
