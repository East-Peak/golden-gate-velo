extends GutTest
## Spherical Earth against the ingest's ellipsoid: a few meters apart at 3 km, irrelevant for a landmark.


func test_matches_the_ingest_projection_at_the_bridge_towers() -> void:
	var geo := GeoLocal.new(37.7995, -122.466)
	var south := geo.to_local(37.8144, -122.4781)
	assert_almost_eq(south.x, -1065.4, 3.0)
	assert_almost_eq(south.y, -1653.9, 3.0)
	var north := geo.to_local(37.8255, -122.4792)
	assert_almost_eq(north.x, -1162.1, 8.0)
	assert_almost_eq(north.y, -2885.9, 8.0)


func test_origin_maps_to_zero_and_north_is_negative_z() -> void:
	var geo := GeoLocal.new(37.7995, -122.466)
	assert_eq(geo.to_local(37.7995, -122.466), Vector2.ZERO)
	assert_lt(geo.to_local(37.80, -122.466).y, 0.0)
	assert_gt(geo.to_local(37.7995, -122.46).x, 0.0)
