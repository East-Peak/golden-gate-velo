extends GutTest
## Where "back to the road" puts the rider, on the real Presidio data: ordered candidates
## {x, z, heading}, nearest road first (lane, then centerline), then along that road, and last the
## route start, a known-safe fallback. Every candidate is rideable ground: inside the map with a margin, not water. Building
## clearance needs the physics world and is the scene's check (test_respawn_scene).

var route: Route
var hf: HeightField
var rng := RandomNumberGenerator.new()


func before_all() -> void:
	route = Route.load_dir("res://data/presidio")
	hf = HeightField.load_dir("res://data/presidio")


func _bad_places() -> Array[Vector2]:
	rng.seed = 5
	var out: Array[Vector2] = []
	var w := (hf.cols - 1) * hf.spacing
	var h := (hf.rows - 1) * hf.spacing
	for corner in [Vector2(hf.x0, hf.z0), Vector2(hf.x0 + w, hf.z0), Vector2(hf.x0, hf.z0 + h), Vector2(hf.x0 + w, hf.z0 + h)]:
		out.append(corner + (corner - Vector2(hf.x0 + w * 0.5, hf.z0 + h * 0.5)).normalized() * 40.0)
	for i in 30:
		out.append(Vector2(hf.x0 + rng.randf_range(-60.0, w + 60.0), hf.z0 + rng.randf_range(-60.0, h + 60.0)))
	for i in 20:  # the eastern third (Marina Green and the city)
		out.append(Vector2(hf.x0 + rng.randf_range(w * 0.67, w + 30.0), hf.z0 + rng.randf_range(0.0, h)))
	for road in route.roads:  # road ends, many clipped at the map's edge
		out.append(Vector2(road.points[-1][0], road.points[-1][2]))
	return out


func test_every_candidate_is_rideable_and_the_last_is_the_route_start() -> void:
	var start := route.point_at(0.0)
	for p in _bad_places():
		var cands := RespawnPlan.candidates(route, hf, p.x, p.y, 0.3)
		assert_gt(cands.size(), 1, "a nearby candidate from (%.0f, %.0f)" % [p.x, p.y])
		for c in cands:
			assert_true(RespawnPlan.rideable(route, hf, c.x, c.z, RespawnPlan.EDGE_MARGIN_M), "candidate (%.1f, %.1f) from (%.0f, %.0f)" % [c.x, c.z, p.x, p.y])
		var last: Dictionary = cands[-1]
		assert_lt(Vector2(last.x - start.x, last.z - start.z).length(), 4.0, "fallback is the route start")


func test_the_first_candidate_is_on_the_nearest_road() -> void:
	for p in [Vector2(100.0, -300.0), Vector2(-700.0, 200.0), Vector2(2200.0, 400.0)]:
		var c: Dictionary = RespawnPlan.candidates(route, hf, p.x, p.y, 0.0)[0]
		assert_eq(route.surface_at(c.x, c.z), Surface.Kind.PAVED, "near (%.0f, %.0f)" % [p.x, p.y])


func test_candidates_face_along_the_road_the_way_the_rider_was_going() -> void:
	var hit := route.nearest_road(100.0, -300.0)
	var c: Dictionary = RespawnPlan.candidates(route, hf, 100.0, -300.0, hit.heading + 0.2)[0]
	assert_almost_eq(wrapf(c.heading - hit.heading, -PI, PI), 0.0, 0.3)
	var back: Dictionary = RespawnPlan.candidates(route, hf, 100.0, -300.0, hit.heading + PI - 0.2)[0]
	assert_almost_eq(absf(wrapf(back.heading - hit.heading, -PI, PI)), PI, 0.3)


func test_water_and_the_map_edge_are_not_rideable() -> void:
	assert_false(RespawnPlan.rideable(route, hf, hf.x0 - 5.0, hf.z0 + 100.0))
	assert_false(RespawnPlan.rideable(route, hf, hf.x0 + 0.5, hf.z0 + 100.0, RespawnPlan.EDGE_MARGIN_M))
	var water := _find(func(x: float, z: float) -> bool: return route.surface_at(x, z) == Surface.Kind.WATER)
	assert_false(RespawnPlan.rideable(route, hf, water.x, water.y))
	var road := route.point_at(100.0)
	assert_true(RespawnPlan.rideable(route, hf, road.x, road.z, RespawnPlan.EDGE_MARGIN_M))


func _find(pred: Callable) -> Vector2:
	rng.seed = 9
	for i in 100000:
		var x := hf.x0 + rng.randf() * (hf.cols - 1) * hf.spacing
		var z := hf.z0 + rng.randf() * (hf.rows - 1) * hf.spacing
		if pred.call(x, z):
			return Vector2(x, z)
	return Vector2.INF


func test_a_candidate_near_the_edge_faces_into_the_map() -> void:
	var east := hf.x0 + (hf.cols - 1) * hf.spacing
	for road in route.roads:
		var end: Array = road.points[-1]
		if end[0] > east - 10.0:
			for c in RespawnPlan.candidates(route, hf, end[0], end[2], PI / 2.0):
				var ahead := Vector2(c.x, c.z) + Vector2(sin(c.heading), -cos(c.heading)) * RespawnPlan.LOOK_AHEAD_M
				assert_true(hf.contains(ahead.x, ahead.y), "from (%.0f, %.0f) facing %.0f deg" % [c.x, c.z, rad_to_deg(c.heading)])
