extends GutTest
## Where the chase camera may be: above the ground, or inside a tunnel's bore when it is there with
## the rider. A tunnel 8 m wide runs east at floor y 10 from x 0 to x 100 under a hill whose ground
## is at y 25; clear height 5 m (at least 3 m), clearance 0.5 m.

const CLEAR := 5.0
const MIN := 3.0
const GAP := 0.5


func _route() -> Route:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road({"id": "t", "kind": "secondary", "width_m": 8.0, "points": [[0, 10, 0], [50, 10, 0], [100, 10, 0]], "level": "tunnel", "layer": -1, "rideable": true, "joins": []})
	return r


func _hill() -> HeightField:
	var h := PackedFloat32Array()
	h.resize(101 * 101)
	h.fill(25.0)
	return HeightField.from_arrays(101, 101, 20.0, -1000.0, -1000.0, h)


func test_in_the_bore_with_the_rider_the_camera_stays_between_floor_and_roof() -> void:
	var room := CameraRoom.bounds(_route(), _hill(), Vector2(40.0, 1.0), 10.0, CLEAR, MIN, GAP)
	assert_almost_eq(room.x, 10.5, 0.0001)
	assert_almost_eq(room.y, 14.5, 0.0001, "under the bore's ceiling")


func test_under_a_tunnels_own_clear_height_and_under_thin_ground_the_ceiling_comes_down() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road({"id": "low", "kind": "secondary", "width_m": 8.0, "clear_m": 4.0, "points": [[0, 10, 0], [50, 10, 0], [100, 10, 0]], "level": "tunnel", "layer": -1, "rideable": true, "joins": []})
	assert_almost_eq(CameraRoom.bounds(r, _hill(), Vector2(40.0, 1.0), 10.0, CLEAR, MIN, GAP).y, 13.5, 0.0001, "its own 4 m")
	var thin := PackedFloat32Array()
	thin.resize(101 * 101)
	thin.fill(13.6)
	var ground := HeightField.from_arrays(101, 101, 20.0, -1000.0, -1000.0, thin)
	assert_almost_eq(CameraRoom.bounds(_route(), ground, Vector2(40.0, 1.0), 10.0, CLEAR, MIN, GAP).y, 13.6 - TunnelCut.WALL_M - GAP, 0.0001, "a roof under the ground")


func test_outside_the_mouth_the_camera_stays_above_the_ground_even_with_the_rider_inside() -> void:
	var room := CameraRoom.bounds(_route(), _hill(), Vector2(-4.0, 0.0), 10.0, CLEAR, MIN, GAP)
	assert_almost_eq(room.x, 25.5, 0.0001, "behind the mouth, over the hill: never under it")
	assert_eq(room.y, INF)


func test_a_rider_on_the_hill_above_keeps_the_camera_above_the_ground() -> void:
	var room := CameraRoom.bounds(_route(), _hill(), Vector2(40.0, 1.0), 25.0, CLEAR, MIN, GAP)
	assert_almost_eq(room.x, 25.5, 0.0001)
	assert_eq(room.y, INF)


func test_on_a_bridge_the_camera_stays_above_the_deck() -> void:
	var r := _route()
	r.add_road({"id": "b", "kind": "secondary", "width_m": 8.0, "points": [[0, 40, 300], [100, 40, 300]], "level": "bridge", "layer": 1, "rideable": true, "joins": []})
	var room := CameraRoom.bounds(r, _hill(), Vector2(50.0, 300.0), 40.0, CLEAR, MIN, GAP, 40.0)
	assert_almost_eq(room.x, 40.5, 0.0001)


func test_a_camera_swung_out_through_a_bore_wall_is_brought_back_inside_it() -> void:
	var inside := 4.0 - TunnelCut.WALL_M - GAP
	var p := CameraRoom.within_bore(_route(), "t", Vector2(40.0, 6.0), GAP)
	assert_almost_eq(p.x, 40.0, 0.0001)
	assert_almost_eq(p.y, inside, 0.0001, "inside the wall by the clearance")
	assert_eq(CameraRoom.within_bore(_route(), "t", Vector2(40.0, -1.0), GAP), Vector2(40.0, -1.0), "already inside")


func test_behind_a_mouth_or_with_the_rider_not_in_a_tunnel_the_camera_goes_where_it_likes() -> void:
	assert_eq(CameraRoom.within_bore(_route(), "t", Vector2(-4.0, 6.0), GAP), Vector2(-4.0, 6.0), "out in the open behind the mouth")
	assert_eq(CameraRoom.within_bore(_route(), "", Vector2(40.0, 6.0), GAP), Vector2(40.0, 6.0), "the rider is on the ground")


func test_in_a_bore_that_doubles_back_the_camera_is_kept_inside_near_its_first_mouth() -> void:
	var r := Route.from_data([], {}, [], Rect2(-1000, -1000, 2000, 2000))
	r.add_road({"id": "h", "kind": "secondary", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0], [100, 10, 100], [50, 10, 100]], "level": "tunnel", "layer": -1, "rideable": true, "joins": []})
	var p := CameraRoom.within_bore(r, "h", Vector2(10.0, 6.0), GAP)
	assert_lt(p.y, 4.0, "brought back inside the wall")
