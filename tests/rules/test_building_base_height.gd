extends GutTest
## The rule the city's buildings must keep: a building stands on its ground. building.gdshader lifts a
## wall vertex by (look_exag - 1) * UV2.x (the base); at exaggeration 1 nothing is added, so the vertex
## BuildingGeometry writes must already be at the base. It is written relative to the base instead, so
## every building is drawn base_y too low (measured in the Presidio: building 288325536 on Lincoln
## Boulevard, base 101.84 m, drawn from -3.0 to 7.45 m over ground drawn at 102.08 m).


func test_a_building_is_drawn_standing_on_its_base() -> void:
	var geo := BuildingGeometry.new()
	var base := 101.84
	geo.add([[0.0, 0.0], [10.0, 0.0], [10.0, 8.0], [0.0, 8.0]], 7.0, base, 3.0, Color.WHITE, Color.GRAY, "flat")
	var exag := 1.0
	var highest := -INF
	for i in geo.walls.verts.size():
		var drawn := geo.walls.verts[i].y + (exag - 1.0) * geo.walls.uv2s[i].x   # as building.gdshader draws it
		highest = maxf(highest, drawn)
	assert_almost_eq(highest, base * exag + 7.0 + BuildingGeometry.PARAPET_M, 0.05, "the wall top is drawn at the base plus the height")
