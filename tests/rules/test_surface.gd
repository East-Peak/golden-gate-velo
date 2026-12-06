extends GutTest


func test_paved_areas_ride_like_road() -> void:
	assert_eq(Surface.from_area_kind("parking"), Surface.Kind.PAVED)
	assert_eq(Surface.from_area_kind("paved"), Surface.Kind.PAVED)


func test_soft_cover_kinds_map_to_their_surfaces() -> void:
	assert_eq(Surface.from_area_kind("sand"), Surface.Kind.SAND)
	assert_eq(Surface.from_area_kind("wood"), Surface.Kind.WOOD)
	assert_eq(Surface.from_area_kind("water"), Surface.Kind.WATER)
	for kind in ["lawn", "grass", "scrub", "wetland", "bare"]:
		assert_eq(Surface.from_area_kind(kind), Surface.Kind.GRASS, kind)
