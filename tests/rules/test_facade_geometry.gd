extends GutTest
## A Marina flat, 8 m on the street (z = 0 side) and 20 m deep, its base 4 m up.

const PTS := [Vector2(0, 0), Vector2(8, 0), Vector2(8, 20), Vector2(0, 20)]


func _desc() -> Dictionary:
	return FacadeStyle.describe({"id": "201006.0042", "height_m": 9.5, "year_built": 1927, "stories": 3, "units": 2,
		"use": "Multi-Family Residential", "hood": "Marina"}, 8.0)


func _geo(street: PackedInt32Array, detail: bool) -> FacadeGeometry:
	var g := FacadeGeometry.new()
	var flat := func(_p: Vector2) -> float: return 0.0
	g.add(PackedVector2Array(PTS), 9.5, 4.0, 3.0, street, _desc(), flat, detail)
	return g


func test_a_street_wall_gets_relief_a_plain_box_does_not() -> void:
	var plain := _geo(PackedInt32Array(), true)
	var dressed := _geo(PackedInt32Array([0]), true)
	assert_gt(dressed.triangle_count(), plain.triangle_count() + 30)


func test_the_far_version_is_the_box_with_painted_windows_only() -> void:
	var far := _geo(PackedInt32Array([0]), false)
	var plain := _geo(PackedInt32Array(), false)
	assert_eq(far.triangle_count(), plain.triangle_count())


func test_vertices_stand_on_the_base_and_reach_the_roof() -> void:
	var g := _geo(PackedInt32Array([0]), true)
	var lo := INF
	var hi := -INF
	for v in g.verts:
		lo = minf(lo, v.y)
		hi = maxf(hi, v.y)
	assert_almost_eq(lo, 4.0 - 3.0, 0.001, "the skirt reaches below the base")
	assert_between(hi, 4.0 + 9.5, 4.0 + 9.5 + 0.2, "the roof line, with a little coping")


func test_bays_project_past_the_street_wall_and_recesses_go_behind_it() -> void:
	var g := _geo(PackedInt32Array([0]), true)
	var out := 0.0
	var back := 0.0
	for v in g.verts:
		out = minf(out, v.z)
		if v.y < 4.0 + 2.5:
			back = maxf(back, v.z if v.z < 1.5 else 0.0)
	assert_lt(out, -0.5, "a bay or cornice stands out from the wall (the street is at -z)")
	assert_gt(back, 0.3, "a garage door is set into the wall")


func test_relief_is_kept_out_of_the_outline_and_walls_are_in_it() -> void:
	var g := _geo(PackedInt32Array([0]), true)
	var flagged := 0
	for i in range(3, g.c0.size(), 4):
		flagged += 1 if g.c0[i] > 0.5 else 0
	assert_gt(flagged, 0)
	assert_lt(flagged, g.verts.size())


func test_front_faces_wind_clockwise_from_outside() -> void:
	var g := _geo(PackedInt32Array([0]), true)
	var wrong := 0
	for i in range(0, g.verts.size(), 3):
		var n := (g.verts[i + 1] - g.verts[i]).cross(g.verts[i + 2] - g.verts[i])
		wrong += 1 if n.dot(g.normals[i]) > 0.0 else 0
	assert_eq(wrong, 0)
