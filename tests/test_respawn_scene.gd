extends GutTest
## Back to the road, in the real scene with building walls: from inside building footprints, from
## the bay, from beyond the map's edges and across the eastern third, a respawn always ends on
## rideable ground clear of every wall, and the rider can pedal away from it without respawning again.

const DT := 1.0 / 60.0
const RIDE_AWAY_S := 3.0
const RIDE_AWAY_M := 3.0

var ride: Node
var bike: BikeController
var hf: HeightField
var route: Route
var rng := RandomNumberGenerator.new()


func before_all() -> void:
	ride = load("res://game/scenes/ride.tscn").instantiate()
	add_child(ride)
	while ride.get("hud") == null:
		await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	bike = ride.bike
	hf = ride.world.height_field
	route = ride.world.route


func after_all() -> void:
	Input.action_release("pedal")
	ride.queue_free()


func _bad_places() -> Array[Vector2]:
	rng.seed = 21
	var out: Array[Vector2] = []
	var w := (hf.cols - 1) * hf.spacing
	var h := (hf.rows - 1) * hf.spacing
	var list: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/presidio/buildings.json"))
	var inside := 0
	while inside < 40:
		var b: Dictionary = list[rng.randi() % list.size()]
		var c := Vector2.ZERO
		for p in b.footprint:
			c += Vector2(p[0], p[1])
		c /= b.footprint.size()
		if route.nearest_road(c.x, c.y, 40.0) != null:  # buildings near a road have wall colliders
			out.append(c)
			inside += 1
	for i in 15:  # beyond the edges
		var side := i % 4
		var t := rng.randf()
		out.append([Vector2(hf.x0 - 30.0, hf.z0 + t * h), Vector2(hf.x0 + w + 30.0, hf.z0 + t * h),
			Vector2(hf.x0 + t * w, hf.z0 - 30.0), Vector2(hf.x0 + t * w, hf.z0 + h + 30.0)][side])
	var water := 0
	while water < 15:
		var p := Vector2(hf.x0 + rng.randf() * w, hf.z0 + rng.randf() * h)
		if route.surface_at(p.x, p.y) == Surface.Kind.WATER:
			out.append(p)
			water += 1
	for i in 20:  # the eastern third: Marina Green and the city
		out.append(Vector2(hf.x0 + rng.randf_range(w * 0.67, w), hf.z0 + rng.randf() * h))
	return out


func _clear(x: float, z: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = BikeController.BODY_RADIUS
	cap.height = BikeController.BODY_HEIGHT
	q.shape = cap
	q.transform = Transform3D(Basis(), Vector3(x, ride.world.visual_y(hf.height_at(x, z)) + BikeController.BODY_HEIGHT * 0.5 + 0.1, z))
	q.exclude = [bike.get_rid()]
	return bike.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func test_respawn_from_bad_places_always_lands_somewhere_rideable_and_clear() -> void:
	for p in _bad_places():
		bike.state = BikeState.at(p.x, p.y, rng.randf_range(-PI, PI))
		bike.respawn()
		var s := bike.state
		var where := "from (%.0f, %.0f) to (%.1f, %.1f)" % [p.x, p.y, s.x, s.z]
		assert_true(RespawnPlan.rideable(route, hf, s.x, s.z, RespawnPlan.EDGE_MARGIN_M), "rideable " + where)
		assert_true(_clear(s.x, s.z), "clear of buildings " + where)


func test_after_a_respawn_the_rider_pedals_away() -> void:
	var respawns := [0]
	var count := func() -> void: respawns[0] += 1
	bike.respawned.connect(count)
	var places := _bad_places()
	Input.action_press("pedal")
	for i in range(0, places.size(), 3):
		var p := places[i]
		bike.state = BikeState.at(p.x, p.y, 0.0)
		bike.respawn()
		var from := Vector2(bike.state.x, bike.state.z)
		respawns[0] = 0
		for k in int(RIDE_AWAY_S / DT):
			bike._physics_process(DT)
		var moved := Vector2(bike.state.x, bike.state.z).distance_to(from)
		assert_eq(respawns[0], 0, "no second respawn after landing at (%.1f, %.1f)" % [from.x, from.y])
		assert_gt(moved, RIDE_AWAY_M, "rode away from (%.1f, %.1f)" % [from.x, from.y])
	Input.action_release("pedal")
	bike.respawned.disconnect(count)
