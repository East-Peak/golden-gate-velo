extends GutTest
## The one surface the bike is on: flat ground at y 0, a bridge over a street, a tunnel through a
## hill. Roads join only where they share a node id.


func _road(id: String, pts: Array, joins: Array, extra := {}) -> Dictionary:
	var r := {"id": id, "kind": "residential", "width_m": 8.0, "points": pts, "level": "ground", "layer": 0, "rideable": true, "joins": joins}
	r.merge(extra, true)
	return r


func _route(extra_roads: Array = []) -> Route:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("west", [[-200, 0, 0], [0, 0, 0]], [[1, 1]]))
	r.add_road(_road("cross", [[0, 0, -100], [0, 0, 0], [0, 0, 100]], [[1, 1]]))
	r.add_road(_road("deck", [[0, 0, 0], [100, 20, 0], [200, 20, 0], [300, 0, 0]], [[0, 1], [3, 2]], {"level": "bridge", "layer": 1}))
	r.add_road(_road("east", [[300, 0, 0], [500, 0, 0]], [[0, 2]]))
	r.add_road(_road("under", [[150, 0, -100], [150, 0, 100]], []))
	for x in extra_roads:
		r.add_road(x)
	return r


func _flat() -> HeightField:
	var h := PackedFloat32Array()
	h.resize(101 * 101)
	return HeightField.from_arrays(101, 101, 20.0, -1000.0, -1000.0, h)


## Rides from a to b in 0.25 m steps (80 km/h is 0.37 m a tick); returns [road ids in order, worst y step, last hit].
func _ride(route: Route, hf: HeightField, surf: RoadSurface, a: Vector2, b: Vector2) -> Array:
	var heading := atan2(b.x - a.x, -(b.y - a.y))
	var n := ceili(a.distance_to(b) / 0.25)
	var seq: Array = []
	var worst := 0.0
	var last_y := NAN
	var hit: RoadSurface.Hit
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		hit = surf.update(route, hf, p.x, p.y, heading)
		if seq.is_empty() or seq[-1] != hit.road_id:
			seq.append(hit.road_id)
		if not is_nan(last_y):
			worst = maxf(worst, absf(hit.y - last_y))
		last_y = hit.y
	return [seq, worst, hit]


func test_open_ground_is_the_terrain() -> void:
	var hit := RoadSurface.new().update(_route(), _flat(), -500.0, 300.0, 0.0)
	assert_eq(hit.road_id, "")
	assert_almost_eq(hit.y, 0.0, 0.0001)


func test_riding_over_the_bridge_goes_onto_the_deck_and_off_at_its_joins() -> void:
	var surf := RoadSurface.new()
	var out := _ride(_route(), _flat(), surf, Vector2(-30, 1), Vector2(330, 1))
	assert_eq(out[0], ["", "deck", ""])
	assert_lt(out[1], 0.06, "the height changes smoothly: no step at the joins")
	var mid := surf.update(_route(), _flat(), 150.0, 1.0, PI / 2.0)
	assert_almost_eq(mid.y, 0.0, 0.0001, "a fresh tracker at mid-span is on the ground below")


func test_on_the_deck_the_height_is_the_decks_and_the_grade_is_its_slope() -> void:
	var surf := RoadSurface.new()
	_ride(_route(), _flat(), surf, Vector2(-30, 1), Vector2(50, 1))
	var hit := surf.update(_route(), _flat(), 50.0, 1.0, PI / 2.0)
	assert_eq(hit.road_id, "deck")
	assert_almost_eq(hit.y, 10.0, 0.001)
	assert_almost_eq(hit.grade, 0.2, 0.001)
	assert_eq(hit.kind, Surface.Kind.PAVED)
	var back := surf.update(_route(), _flat(), 50.0, 1.0, -PI / 2.0)
	assert_almost_eq(back.grade, -0.2, 0.001, "riding the other way it is a descent")


func test_the_street_under_the_bridge_stays_on_the_ground() -> void:
	var out := _ride(_route(), _flat(), RoadSurface.new(), Vector2(150, -90), Vector2(150, 90))
	assert_eq(out[0], [""])
	assert_almost_eq(out[1], 0.0, 0.0001)


func test_crossing_the_junction_at_the_bridge_end_does_not_climb_onto_it() -> void:
	var out := _ride(_route(), _flat(), RoadSurface.new(), Vector2(1, -50), Vector2(1, 50))
	assert_eq(out[0], [""])


func test_the_deck_cannot_be_left_sideways() -> void:
	var surf := RoadSurface.new()
	_ride(_route(), _flat(), surf, Vector2(-30, 1), Vector2(150, 1))
	var hit := surf.update(_route(), _flat(), 150.0, 12.0, PI)
	assert_eq(hit.road_id, "deck")
	assert_true(hit.held)
	assert_almost_eq(hit.z, 4.0 - RoadSurface.EDGE_MARGIN_M, 0.001, "held at the deck edge")
	assert_almost_eq(hit.x, 150.0, 0.001)
	assert_almost_eq(hit.y, 20.0, 0.001)


func test_turning_back_on_the_deck_comes_down_where_it_went_up() -> void:
	var surf := RoadSurface.new()
	var up := _ride(_route(), _flat(), surf, Vector2(-30, 1), Vector2(120, 1))
	var down := _ride(_route(), _flat(), surf, Vector2(120, 1), Vector2(-30, 1))
	assert_eq(up[0], ["", "deck"])
	assert_eq(down[0], ["deck", ""])
	assert_lt(down[1], 0.06)


func test_a_bridge_made_of_two_ways_hands_over_at_their_shared_node() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("west", [[-200, 0, 0], [0, 0, 0]], [[1, 1]]))
	r.add_road(_road("b1", [[0, 0, 0], [100, 20, 0], [150, 20, 0]], [[0, 1], [2, 5]], {"level": "bridge"}))
	r.add_road(_road("b2", [[150, 20, 0], [200, 20, 0], [300, 0, 0]], [[0, 5], [2, 2]], {"level": "bridge"}))
	r.add_road(_road("east", [[300, 0, 0], [500, 0, 0]], [[0, 2]]))
	var out := _ride(r, _flat(), RoadSurface.new(), Vector2(-30, 1), Vector2(330, 1))
	assert_eq(out[0], ["", "b1", "b2", ""])
	assert_lt(out[1], 0.06)


func test_a_bridge_that_cannot_be_ridden_is_never_boarded() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("west", [[-200, 0, 0], [0, 0, 0]], [[1, 1]]))
	r.add_road(_road("fwy", [[0, 0, 0], [100, 20, 0], [300, 20, 0]], [[0, 1]], {"level": "bridge", "rideable": false}))
	var out := _ride(r, _flat(), RoadSurface.new(), Vector2(-30, 1), Vector2(200, 1))
	assert_eq(out[0], [""])


## A hill 30 m high over x 100..200; the tunnel runs level at y 0 under it.
func test_a_tunnel_is_ridden_at_its_own_floor_not_over_the_hill() -> void:
	var h := PackedFloat32Array()
	for r in 101:
		for c in 101:
			var x := -1000.0 + c * 20.0
			h.append(30.0 if x >= 100.0 and x <= 200.0 else 0.0)
	var hill := HeightField.from_arrays(101, 101, 20.0, -1000.0, -1000.0, h)
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("west", [[-200, 0, 0], [60, 0, 0]], [[1, 1]]))
	r.add_road(_road("bore", [[60, 0, 0], [240, 0, 0]], [[0, 1], [1, 2]], {"level": "tunnel", "layer": -1}))
	r.add_road(_road("east", [[240, 0, 0], [500, 0, 0]], [[0, 2]]))
	var surf := RoadSurface.new()
	var out := _ride(r, hill, surf, Vector2(-30, 1), Vector2(150, 1))
	assert_eq(out[0], ["", "bore"])
	assert_almost_eq(out[2].y, 0.0, 0.0001, "inside the hill at the tunnel floor")
	assert_eq(out[2].level, "tunnel")


func test_past_the_end_of_a_tunnel_the_rider_leaves_it_turning_into_the_street_beyond() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("bore", [[0, 0, 0], [100, 0, 0]], [[1, 7]], {"level": "tunnel", "layer": -1}))
	r.add_road(_road("south", [[100, 0, 0], [100, 0, 100]], [[0, 7]]))
	var surf := RoadSurface.new()
	surf.road_id = "bore"  # riding east inside it
	assert_eq(surf.update(r, _flat(), 99.0, 1.0, PI * 0.75).road_id, "bore", "still inside, already turning")
	var out := surf.update(r, _flat(), 101.5, 1.5, PI * 0.6)  # past the mouth, heading across the street
	assert_eq(out.road_id, "", "out on the ground")


func test_once_out_past_its_end_a_tunnel_is_not_boarded_again_at_a_join_inside_it() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("bore", [[0, 0, 0], [94, 0, 0], [100, 0, 0]], [[1, 8], [2, 7]], {"level": "tunnel", "layer": -1}))
	r.add_road(_road("spur", [[94, 0, 0], [94, 0, -100]], [[0, 8]]))  # a lane that leaves the bore near its mouth
	r.add_road(_road("out", [[100, 0, 0], [300, 0, 0]], [[0, 7]]))
	var surf := RoadSurface.new()
	surf.road_id = "bore"
	assert_eq(surf.update(r, _flat(), 100.3, 0.2, PI / 2.0).road_id, "", "out of the mouth")
	assert_eq(surf.update(r, _flat(), 100.5, 0.2, PI / 2.0).road_id, "", "and staying out")


func test_reset_puts_the_rider_back_on_the_ground() -> void:
	var surf := RoadSurface.new()
	_ride(_route(), _flat(), surf, Vector2(-30, 1), Vector2(150, 1))
	assert_eq(surf.road_id, "deck")
	surf.reset()
	assert_eq(surf.update(_route(), _flat(), 150.0, 1.0, 0.0).road_id, "")


func test_a_deck_that_has_gone_from_the_route_drops_the_rider_to_the_ground() -> void:
	var r := _route()
	var surf := RoadSurface.new()
	_ride(r, _flat(), surf, Vector2(-30, 1), Vector2(150, 1))
	r.remove_road("deck")
	assert_eq(surf.update(r, _flat(), 150.0, 1.0, PI / 2.0).road_id, "")


func test_on_the_ground_the_surface_kind_is_what_covers_it() -> void:
	var r := Route.from_data([], {}, [{"kind": "sand", "polygon": [[-600, 200], [-400, 200], [-400, 400], [-600, 400]]}], Rect2(-1000, -1000, 2000, 2000))
	assert_eq(RoadSurface.new().update(r, _flat(), -500.0, 300.0, 0.0).kind, Surface.Kind.SAND)


## A deck that turns back on itself: (0,0) -> (100,0) -> (100,100) -> (50,100). Near its start the
## bike is not "past" its far end, though it lies on the far end's outward side.
func test_a_structure_that_doubles_back_is_boarded_near_its_start() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road(_road("west", [[-200, 0, 0], [0, 0, 0]], [[1, 1]]))
	r.add_road(_road("hook", [[0, 0, 0], [100, 0, 0], [100, 0, 100], [50, 0, 100]], [[0, 1], [3, 2]], {"level": "bridge"}))
	r.add_road(_road("back", [[50, 0, 100], [-100, 0, 100]], [[0, 2]]))
	var out := _ride(r, _flat(), RoadSurface.new(), Vector2(-30, 1), Vector2(60, 1))
	assert_eq(out[0], ["", "hook"])


func test_past_an_end_is_judged_on_the_nearest_segment() -> void:
	var hook := _road("hook", [[0, 0, 0], [100, 0, 0], [100, 0, 100], [50, 0, 100]], [], {"level": "bridge"})
	assert_false(RoadSurface.past_end(hook, 3, Vector2(5, 1)), "beside the start, not past the far end")
	assert_true(RoadSurface.past_end(hook, 3, Vector2(45, 101)), "beyond the far end")
	assert_true(RoadSurface.past_end(hook, 0, Vector2(-2, 0)), "before the start")


func test_a_rider_can_be_placed_on_a_structure_by_its_id() -> void:
	var surf := RoadSurface.new()
	surf.reset("deck")
	var hit := surf.update(_route(), _flat(), 150.0, 1.0, PI / 2.0)
	assert_eq(hit.road_id, "deck")
	assert_almost_eq(hit.y, 20.0, 0.001)
