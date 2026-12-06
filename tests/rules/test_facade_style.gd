extends GutTest


func _b(over: Dictionary) -> Dictionary:
	var b := {"id": "201006.0001", "height_m": 9.5, "year_built": 1927, "stories": 3, "units": 4,
		"use": "Multi-Family Residential", "hood": "Marina"}
	b.merge(over, true)
	return b


func test_neighborhoods_map_to_style_families() -> void:
	assert_eq(FacadeStyle.family("Marina"), "marina")
	assert_eq(FacadeStyle.family("Outer Richmond"), "richmond")
	assert_eq(FacadeStyle.family("Inner Richmond"), "richmond")
	assert_eq(FacadeStyle.family("Financial District South"), "downtown")
	assert_eq(FacadeStyle.family("South of Market"), "downtown")
	assert_eq(FacadeStyle.family("Noe Valley"), "city")
	assert_eq(FacadeStyle.family(null), "city")


func test_eras_follow_the_year_built() -> void:
	assert_eq(FacadeStyle.era(1895), "victorian")
	assert_eq(FacadeStyle.era(1912), "edwardian")
	assert_eq(FacadeStyle.era(1928), "interwar")
	assert_eq(FacadeStyle.era(1962), "midcentury")
	assert_eq(FacadeStyle.era(1999), "modern")


func test_a_marina_flat_gets_a_garage_a_bay_and_light_stucco() -> void:
	var d := FacadeStyle.describe(_b({}), 8.0)
	assert_eq(d.family, "marina")
	assert_eq(d.era, "interwar")
	assert_eq(d.ground, "garage")
	assert_eq(d.floors, 3)
	assert_ne(d.bay, "none")
	assert_eq(d.material, "stucco")
	assert_gt(d.wall.get_luminance(), 0.55, "Marina stucco is pale")


func test_a_richmond_row_house_gets_an_angled_bay_over_a_garage() -> void:
	var d := FacadeStyle.describe(_b({"hood": "Outer Richmond", "year_built": 1924, "height_m": 8.5, "stories": 2, "units": 2}), 7.6)
	assert_eq(d.family, "richmond")
	assert_eq(d.ground, "garage")
	assert_eq(d.bay, "angled")


func test_a_prewar_downtown_office_has_storefronts_a_cornice_and_punched_windows() -> void:
	var d := FacadeStyle.describe(_b({"hood": "Financial District South", "year_built": 1909, "height_m": 34.0, "stories": 9, "units": 0, "use": "Commercial Office"}), 40.0)
	assert_eq(d.ground, "storefront")
	assert_eq(d.cornice, "heavy")
	assert_eq(d.windows, "punched")
	assert_eq(d.bay, "none")
	assert_true(d.material in ["brick", "stone", "terracotta"])


func test_a_modern_tower_is_a_curtain_wall_over_a_lobby() -> void:
	var d := FacadeStyle.describe(_b({"hood": "Financial District South", "year_built": 1985, "height_m": 120.0, "stories": 30, "units": 0, "use": "Commercial Office"}), 45.0)
	assert_eq(d.windows, "curtain")
	assert_eq(d.ground, "lobby")
	assert_eq(d.cornice, "none")


func test_a_story_count_that_cannot_fit_the_height_is_replaced_from_the_height() -> void:
	var d := FacadeStyle.describe(_b({"stories": 1, "height_m": 9.6}), 8.0)
	assert_eq(d.floors, 3)
	assert_false(d.stories_from_data)
	var e := FacadeStyle.describe(_b({"stories": 3, "height_m": 9.6}), 8.0)
	assert_true(e.stories_from_data)


func test_an_unknown_year_is_inferred_from_the_neighborhood() -> void:
	var d := FacadeStyle.describe(_b({"year_built": null}), 8.0)
	assert_eq(d.era, "interwar")
	assert_false(d.year_from_data)


func test_floor_heights_fill_the_wall() -> void:
	for h in [7.0, 9.5, 12.0, 34.0, 120.0]:
		var d := FacadeStyle.describe(_b({"height_m": h, "stories": null}), 10.0)
		var filled: float = d.ground_h + (d.floors - 1) * d.floor_h + d.roof_zone_h
		assert_almost_eq(filled, h, 0.01, "height %s" % h)
		assert_between(d.floor_h, 2.6, 4.6, "floor height at %s" % h)


func test_a_narrow_frontage_gets_no_bay() -> void:
	assert_eq(FacadeStyle.describe(_b({}), 3.0).bay, "none")


func test_the_same_building_always_dresses_the_same() -> void:
	var a := FacadeStyle.describe(_b({}), 8.0)
	var b := FacadeStyle.describe(_b({}), 8.0)
	assert_eq(a, b)


func test_neighbors_differ_in_color() -> void:
	var colors := {}
	for i in 24:
		var d := FacadeStyle.describe(_b({"id": "201006.%04d" % (i * 37)}), 8.0)
		colors[d.wall.to_html()] = true
	assert_gt(colors.size(), 8)


func test_a_wide_apartment_house_gets_a_lobby_entry_and_several_garages() -> void:
	var d := FacadeStyle.describe(_b({"units": 15, "height_m": 11.0, "stories": 3}), 22.0)
	assert_eq(d.ground, "garages")


func test_the_roll_counts_living_floors_over_the_garage() -> void:
	var d := FacadeStyle.describe(_b({"hood": "Outer Richmond", "year_built": 1948, "height_m": 9.1, "stories": 2, "units": 2}), 7.6)
	assert_eq(d.floors, 3)
	assert_true(d.stories_from_data)


func test_a_rebuild_era_downtown_hotel_is_brick() -> void:
	for i in 12:
		var d := FacadeStyle.describe(_b({"id": "201006.%04d" % (i * 53), "hood": "Financial District South",
			"year_built": 1909, "height_m": 37.0, "stories": 9, "units": 0, "use": "Commercial Hotel"}), 60.0)
		assert_eq(d.material, "brick")


func test_rebuild_era_downtown_is_mostly_brick_and_the_twenties_mostly_terracotta() -> void:
	var counts := {1910: {}, 1926: {}}
	for year: int in counts:
		for i in 200:
			var d := FacadeStyle.describe(_b({"id": "201006.%04d" % i, "hood": "Financial District South",
				"year_built": year, "height_m": 30.0, "stories": 8, "units": 0, "use": "Commercial Office"}), 30.0)
			counts[year][d.material] = counts[year].get(d.material, 0) + 1
	assert_gt(counts[1910].get("brick", 0), 90)
	assert_gt(counts[1926].get("terracotta", 0), 80)


func test_a_glass_tower_is_dressed_on_every_side_and_a_masonry_block_only_on_its_streets() -> void:
	var tower := FacadeStyle.describe(_b({"hood": "Financial District South", "year_built": 1985, "height_m": 120.0, "stories": 30, "units": 0, "use": "Commercial Office"}), 45.0)
	var block := FacadeStyle.describe(_b({"hood": "Financial District South", "year_built": 1909, "height_m": 34.0, "stories": 9, "units": 0, "use": "Commercial Office"}), 40.0)
	var flat := FacadeStyle.describe(_b({}), 8.0)
	assert_true(FacadeStyle.all_sides(tower))
	assert_false(FacadeStyle.all_sides(block))
	assert_false(FacadeStyle.all_sides(flat))


func _palace(over: Dictionary = {}) -> Dictionary:
	var b := {"hood": "Financial District South", "year_built": 1909, "height_m": 37.0, "stories": 9, "units": 0, "use": "Commercial Hotel"}
	b.merge(over, true)
	return FacadeStyle.describe(_b(b), 60.0)


func test_prewar_masonry_has_small_windows_in_wide_bays() -> void:
	var d := _palace()
	assert_between(float(d.win_w), 1.1, 1.3)
	assert_between(float(d.pitch), 3.4, 4.0)
	assert_lt(float(d.win_w) / float(d.pitch), 0.4, "wall area dominates")


func test_masonry_gets_a_distinct_base_of_one_or_two_floors() -> void:
	var d := _palace()
	assert_true(d.base_floors in [1, 2])
	var tall := _palace({"id": "201006.9", "height_m": 60.0, "stories": 15, "use": "Commercial Office"})
	assert_eq(tall.base_floors, 2)
	assert_eq(FacadeStyle.describe(_b({}), 8.0).base_floors, 0, "stucco flats have no masonry base")


func test_downtown_masonry_is_dark_and_muted() -> void:
	for i in 30:
		var d := _palace({"id": "201006.%04d" % (i * 7), "use": "Commercial Office"})
		var c: Color = d.wall
		if d.material == "brick" or d.material == "stone":
			assert_lt(c.v, 0.62, "SF masonry in shade is dark")
			assert_lt(c.s, 0.40, "and not orange")


func test_trim_stands_apart_from_the_wall() -> void:
	for i in 60:
		var d := FacadeStyle.describe(_b({"id": "201006.%04d" % (i * 13), "hood": "Outer Richmond" if i % 2 else "Marina"}), 8.0)
		var w: Color = d.wall
		var t: Color = d.trim
		assert_gt(absf(w.r - t.r) + absf(w.g - t.g) + absf(w.b - t.b), 0.12)


func test_residential_walls_span_more_than_cream() -> void:
	var greenish := 0
	var warm := 0
	var gray := 0
	for i in 120:
		var c: Color = FacadeStyle.describe(_b({"id": "201006.%04d" % (i * 11), "hood": "Outer Richmond" if i % 2 else "Marina"}), 8.0).wall
		if c.g > c.r + 0.02:
			greenish += 1
		elif c.r > c.b + 0.12 and c.s > 0.12:
			warm += 1
		elif c.s < 0.06:
			gray += 1
	assert_gt(greenish, 5)
	assert_gt(warm, 10)
	assert_gt(gray, 5)
