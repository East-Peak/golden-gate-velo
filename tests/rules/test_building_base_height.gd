extends GutTest
## The rule the city's buildings keep (stated in BuildingGeometry's header): drawn vertices are at their
## true height, and the shaders add (look_exag - 1) * base, so a building stands on its ground at any
## exaggeration; collider faces are relative to the base and their body sits at base * exaggeration, so
## the walls you hit are where the walls are drawn. Measured before the fix in the Presidio: building
## 288325536 on Lincoln Boulevard, base 101.84 m, walls drawn at -3.0..7.45 m over ground drawn at 102.08 m.

const BASE := 101.84
const HEIGHT := 7.0


func _geo() -> BuildingGeometry:
	var geo := BuildingGeometry.new()
	geo.add([[0.0, 0.0], [10.0, 0.0], [10.0, 8.0], [0.0, 8.0]], HEIGHT, BASE, 3.0, Color.WHITE, Color.GRAY, "flat")
	return geo


## The highest wall vertex as building.gdshader (and the outline hull) draws it.
func _drawn_top(geo: BuildingGeometry, exag: float) -> float:
	var top := -INF
	for i in geo.walls.verts.size():
		top = maxf(top, geo.walls.verts[i].y + (exag - 1.0) * geo.walls.uv2s[i].x)
	return top


func test_a_building_is_drawn_standing_on_its_base() -> void:
	for exag in [1.0, 1.2]:
		assert_almost_eq(_drawn_top(_geo(), exag), BASE * exag + HEIGHT + BuildingGeometry.PARAPET_M, 0.05,
			"the wall top is drawn at the (exaggerated) base plus the height")


func test_the_roof_is_drawn_on_the_walls() -> void:
	var geo := _geo()
	var top := -INF
	for i in geo.roofs.verts.size():
		top = maxf(top, geo.roofs.verts[i].y + (1.2 - 1.0) * geo.roofs.uv2s[i].x)
	assert_almost_eq(top, BASE * 1.2 + HEIGHT, 0.05)


func test_colliders_stay_where_the_walls_are_drawn_at_any_exaggeration() -> void:
	var batch: BuildingBatch = autofree(BuildingBatch.new())
	var geo := _geo()
	batch._add_collider(geo, BASE, "x")
	var body: StaticBody3D = batch._bodies[-1].node
	var face_top := -INF
	for v in geo.wall_faces:
		face_top = maxf(face_top, v.y)
	for exag in [1.0, 1.2, 1.5]:
		batch.apply_exaggeration(exag)
		assert_almost_eq(body.position.y + face_top, _drawn_top(geo, exag), 0.05)
