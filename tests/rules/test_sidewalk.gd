extends GutTest


func _line() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(0, -100)])   # a street running north


func test_each_side_runs_from_the_roadway_edge_to_the_building_line() -> void:
	var p := Sidewalk.plan(_line(), 5.0, Vector2(9.0, 8.0), [])
	assert_eq(p.sides.size(), 2)
	var right: Dictionary = p.sides[0]   # right of the direction of travel: east for a street running north
	assert_almost_eq(right.curb[0], Vector2(5.0, 0.0), Vector2.ONE * 0.01)
	assert_almost_eq(right.back[1], Vector2(9.0, -100.0), Vector2.ONE * 0.01)
	var left: Dictionary = p.sides[1]
	assert_almost_eq(left.curb[0], Vector2(-5.0, 0.0), Vector2.ONE * 0.01)
	assert_almost_eq(left.back[0], Vector2(-8.0, 0.0), Vector2.ONE * 0.01)


func test_no_sidewalk_where_the_buildings_stand_at_the_roadway_edge() -> void:
	var p := Sidewalk.plan(_line(), 5.0, Vector2(5.2, 9.0), [])
	assert_eq(p.sides.size(), 1)
	assert_almost_eq(p.sides[0].back[0].x, -9.0, 0.01)


func test_a_garage_cuts_a_driveway_across_its_side_with_flared_ends() -> void:
	var p := Sidewalk.plan(_line(), 5.0, Vector2(9.0, 8.0), [[Vector2(9.0, -40.0), Vector2(9.0, -42.5)]])
	var right: Dictionary = p.sides[0]
	assert_eq(right.cuts.size(), 1)
	var cut: Vector2 = right.cuts[0]   # along-street meters from the line's start
	assert_almost_eq(cut.x, 40.0 - Sidewalk.FLARE_M, 0.01)
	assert_almost_eq(cut.y, 42.5 + Sidewalk.FLARE_M, 0.01)
	assert_eq(p.sides[1].cuts.size(), 0)


func test_overlapping_driveways_merge() -> void:
	var p := Sidewalk.plan(_line(), 5.0, Vector2(9.0, 8.0), [[Vector2(9, -40), Vector2(9, -42.5)], [Vector2(9, -43), Vector2(9, -45.5)]])
	assert_eq(p.sides[0].cuts.size(), 1)


func test_the_building_line_is_the_typical_front_distance_each_side() -> void:
	var fronts := PackedVector2Array([Vector2(9, -10), Vector2(9.4, -20), Vector2(8.8, -30), Vector2(30, -40), Vector2(-7.5, -10), Vector2(-7.7, -60)])
	var lines := Sidewalk.building_lines(_line(), fronts, 5.0)
	assert_almost_eq(lines.x, 9.0, 0.01)
	assert_almost_eq(lines.y, 7.6, 0.01)


func test_a_side_with_no_buildings_gets_the_standard_width() -> void:
	var lines := Sidewalk.building_lines(_line(), PackedVector2Array([Vector2(9, -10)]), 5.0)
	assert_almost_eq(lines.y, 5.0 + Sidewalk.STANDARD_WIDTH_M, 0.01)


func test_on_a_wide_street_the_curb_stands_a_standard_sidewalk_in_from_the_buildings() -> void:
	var p := Sidewalk.plan(_line(), 3.3, Vector2(9.75, 9.75), [])   # travel lanes 6.6 m, parking between
	assert_almost_eq(p.sides[0].curb[0].x, 9.75 - Sidewalk.TYPICAL_WALK_M, 0.01)
	assert_almost_eq(p.sides[1].curb[0].x, -(9.75 - Sidewalk.TYPICAL_WALK_M), 0.01)
