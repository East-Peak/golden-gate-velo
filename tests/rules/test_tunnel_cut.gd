extends GutTest
## A tunnel 8 m wide running east at floor y 10 from x 0 to x 100; clear height 5 m.


func _cut() -> TunnelCut:
	return TunnelCut.new([{"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0]]},
		{"id": "g", "level": "ground", "width_m": 8.0, "points": [[0, 30, 50], [100, 30, 50]]}], 5.0)


func test_ground_lower_than_the_tunnel_roof_inside_its_corridor_is_cut() -> void:
	var c := _cut()
	assert_true(c.hides(50.0, 2.0, 12.0), "below the roof at 15 m")
	assert_true(c.hides(0.0, -3.9, 14.9), "at the mouth, inside the width")


func test_ground_above_the_roof_stays() -> void:
	assert_false(_cut().hides(50.0, 0.0, 15.5), "the hill over the bore")


func test_ground_outside_the_corridor_stays() -> void:
	var c := _cut()
	assert_false(c.hides(50.0, 4.5, 12.0))
	assert_false(c.hides(-3.0, 0.0, 12.0), "before the mouth")
	assert_false(c.hides(50.0, 50.0, 0.0), "ground roads cut nothing")


func test_no_tunnels_means_nothing_to_cut() -> void:
	assert_true(TunnelCut.new([], 5.0).is_empty())
	assert_false(_cut().is_empty())
