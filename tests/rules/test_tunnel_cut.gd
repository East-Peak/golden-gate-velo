extends GutTest
## A tunnel 8 m wide running east at floor y 10 from x 0 to x 100; clear height 5 m.


func _cut() -> TunnelCut:
	return TunnelCut.new([{"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0]]},
		{"id": "g", "level": "ground", "width_m": 8.0, "points": [[0, 30, 50], [100, 30, 50]]}], 5.0, 3.0)


func test_ground_lower_than_the_tunnel_roof_inside_its_corridor_is_cut() -> void:
	var c := _cut()
	assert_lt(c.margin(50.0, 2.0, 12.0), 0.0, "below the roof at 15 m")
	assert_lt(c.margin(0.5, -3.9, 14.9), 0.0, "at the mouth, inside the width")


func test_ground_above_the_roof_stays() -> void:
	assert_almost_eq(_cut().margin(50.0, 0.0, 15.5), 0.5, 0.0001, "the hill over the bore, half a meter above the roof")


func test_ground_outside_the_corridor_stays_by_its_distance_from_the_wall() -> void:
	var c := _cut()
	assert_almost_eq(c.margin(50.0, 4.5, 12.0), 0.5, 0.0001, "half a meter outside the wall")
	assert_almost_eq(c.margin(-3.0, 0.0, 12.0), 3.0, 0.0001, "before the mouth")
	assert_gt(c.margin(50.0, 50.0, 0.0), 0.0, "ground roads cut nothing")


func test_the_margin_is_the_distance_to_the_nearest_face_of_the_cut() -> void:
	assert_almost_eq(_cut().margin(50.0, 3.0, 12.0), -1.0, 0.0001, "a meter inside the wall, three under the roof")


func test_the_three_faces_of_the_cut_are_measured_apart() -> void:
	var f := _cut().fields(50.0, 3.0, 12.0)
	assert_almost_eq(f.x, -1.0, 0.0001, "a meter inside the wall")
	assert_almost_eq(f.y, -3.0, 0.0001, "three under the roof")
	assert_almost_eq(f.z, -50.0, 0.0001, "fifty from the nearer mouth")
	assert_gt(_cut().fields(500.0, 300.0, 0.0).x, 0.0, "far from any tunnel")


func test_inside_the_bore_is_between_the_mouths_and_the_walls() -> void:
	var t: Dictionary = {"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0]]}
	assert_true(TunnelCut.inside(t, Vector2(50.0, 3.0)))
	assert_false(TunnelCut.inside(t, Vector2(50.0, 4.5)), "outside the wall")
	assert_false(TunnelCut.inside(t, Vector2(-1.0, 0.0)), "before the mouth")
	assert_false(TunnelCut.inside(t, Vector2(101.0, 0.0)), "past the far mouth")


func test_a_tunnel_with_its_own_clear_height_is_cut_to_that() -> void:
	var c := TunnelCut.new([{"id": "t", "level": "tunnel", "width_m": 8.0, "clear_m": 4.0, "points": [[0, 10, 0], [100, 10, 0]]}], 5.0, 3.0)
	assert_almost_eq(c.margin(50.0, 0.0, 14.5), 0.5, 0.0001)


func test_thin_ground_over_the_bore_is_kept_and_the_ceiling_goes_under_it() -> void:
	var h := PackedFloat32Array()
	h.resize(101 * 101)
	h.fill(13.5)  # 3.5 m over the floor: less than the clear height and a roof
	var hill := HeightField.from_arrays(101, 101, 4.0, -200.0, -200.0, h)
	var c := TunnelCut.new([{"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [50, 10, 0], [100, 10, 0]]}], 5.0, 3.0, hill)
	assert_almost_eq(c.margin(50.0, 0.0, 13.5), TunnelCut.WALL_M, 0.0001, "the ground stays, a roof above the ceiling")


func test_no_tunnels_means_nothing_to_cut() -> void:
	assert_true(TunnelCut.new([], 5.0, 3.0).is_empty())
	assert_false(_cut().is_empty())


## A bore that turns back on itself: (0,0) -> (100,0) -> (100,100) -> (50,100).
func test_a_bore_that_doubles_back_is_cut_near_its_first_mouth() -> void:
	var c := TunnelCut.new([{"id": "h", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0], [100, 10, 100], [50, 10, 100]]}], 5.0, 3.0)
	assert_lt(c.margin(10.0, 1.0, 12.0), 0.0, "inside the bore near its first mouth")
	assert_gt(c.margin(45.0, 100.0, 12.0), 0.0, "past its far mouth")
	assert_true(TunnelCut.inside({"id": "h", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0], [100, 10, 100], [50, 10, 100]]}, Vector2(10.0, 1.0)))
