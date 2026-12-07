extends GutTest
## A sheet view: a real lat/lon, a compass heading (clockwise from north), a height above the ground and the
## photo's field of view, as a camera in the game's frame (x east, z south, y up).

const GEO := [37.7995, -122.466]


func _view(extra: Dictionary = {}) -> LandmarkView:
	var d := {"lat": 37.7995, "lon": -122.466, "eye_m": 1.7, "heading_deg": 0.0, "pitch_deg": 0.0, "hfov_deg": 40.0, "photo": "p.jpg"}
	d.merge(extra, true)
	return LandmarkView.from_dict(d, GeoLocal.new(GEO[0], GEO[1]))


func _forward(v: LandmarkView) -> Vector3:
	return -v.camera_transform(0.0, 1.0).basis.z


func test_heading_zero_looks_north_which_is_minus_z() -> void:
	assert_almost_eq(_forward(_view()).z, -1.0, 0.001)


func test_heading_ninety_looks_east() -> void:
	var f := _forward(_view({"heading_deg": 90.0}))
	assert_almost_eq(f.x, 1.0, 0.001)
	assert_almost_eq(f.z, 0.0, 0.001)


func test_heading_270_looks_west_and_180_south() -> void:
	assert_almost_eq(_forward(_view({"heading_deg": 270.0})).x, -1.0, 0.001)
	assert_almost_eq(_forward(_view({"heading_deg": 180.0})).z, 1.0, 0.001)


func test_pitch_up_raises_the_gaze() -> void:
	assert_almost_eq(_forward(_view({"pitch_deg": 30.0})).y, sin(deg_to_rad(30.0)), 0.001)


func test_the_eye_is_over_the_stretched_ground() -> void:
	assert_almost_eq(_view().camera_transform(50.0, 1.2).origin.y, 50.0 * 1.2 + 1.7, 0.001)


func test_the_view_stands_at_its_local_point() -> void:
	var v := _view({"lat": 37.80, "lon": -122.466})
	assert_almost_eq(v.at.x, 0.0, 0.5)
	assert_lt(v.at.y, 0.0, "north of the origin is -z")


func test_the_vertical_field_follows_the_horizontal_and_the_aspect() -> void:
	var v := _view({"hfov_deg": 60.0})
	assert_almost_eq(v.vfov_deg(1.6), rad_to_deg(2.0 * atan(tan(deg_to_rad(30.0)) / 1.6)), 0.001)


func test_every_landmark_has_a_far_and_a_near_view_in_the_file() -> void:
	var views := LandmarkView.load_all("res://data/landmarks/views.json", GeoLocal.new(GEO[0], GEO[1]))
	for id in ["golden_gate_bridge", "palace_of_fine_arts", "sutro_tower"]:
		assert_true(views.has(id), id)
		assert_true(views[id].has("far") and views[id].has("near"), id)
		assert_ne(views[id].far.photo, "")
