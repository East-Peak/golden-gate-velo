extends GutTest
## In front of a tunnel mouth, inside the bore's width, the lidar ground blurs the portal's headwall
## into a slope across the opening; the apron cuts it down to a floor out to where the ground across
## the whole width meets the road. A tunnel 8 m wide runs east at floor y 10 from x 0 to x 100, so
## its start mouth looks west (out of it is -x) and its edges are the lines z = -4 and z = 4.

const MAX_M := 6.0
const CLEAR_M := 0.1


func _bore() -> Dictionary:
	return {"id": "t", "level": "tunnel", "width_m": 8.0, "points": [[0, 10, 0], [100, 10, 0]]}


## Ground west of the mouth: the street at 10, and north of z 3 a bank (ridge_m high at the mouth)
## that comes down to the street `fall_m` out from it (never, if fall_m is 0).
func _ground(ridge_m: float, fall_m: float) -> HeightField:
	var h := PackedFloat32Array()
	for zi in 21:
		for xi in 21:
			var x := -20.0 + xi
			var bank := ridge_m * (clampf(1.0 + x / fall_m, 0.0, 1.0) if fall_m > 0.0 else 1.0)
			h.append(10.0 + (bank if zi - 10 >= 3 else 0.0))
	return HeightField.from_arrays(21, 21, 1.0, -20.0, -10.0, h)


func test_a_mouth_where_the_ground_is_already_down_at_the_floor_has_no_apron() -> void:
	var a := TunnelApron.of(_bore(), _ground(0.0, 0.0), MAX_M, CLEAR_M)
	assert_eq(a[0], {})


func test_the_apron_reaches_out_to_where_the_ground_across_meets_the_road() -> void:
	var a: Dictionary = TunnelApron.of(_bore(), _ground(3.0, 4.0), MAX_M, CLEAR_M)[0]
	assert_almost_eq(float(a.length), 4.0, 0.001, "the bank is down at the street 4 m out")
	assert_almost_eq(float(a.y_end), 10.0, 0.001)
	assert_almost_eq(TunnelApron.floor_at(a, 0.0), 10.0, 0.001, "starts at the bore's floor")
	var bank: PackedFloat32Array = a.right if (a.side as Vector2).y < 0.0 else a.left
	assert_almost_eq(bank[0], 13.0, 0.001, "the ground along the bank side, from the mouth out")


func test_the_apron_is_never_longer_than_its_most() -> void:
	var a: Dictionary = TunnelApron.of(_bore(), _ground(3.0, 0.0), MAX_M, CLEAR_M)[0]
	assert_almost_eq(float(a.length), MAX_M, 0.001)


func test_ground_rising_across_the_opening_is_cut_down_to_the_apron_and_nothing_else() -> void:
	var c := TunnelCut.new([_bore()], 5.0, 3.0, _ground(3.0, 4.0), MAX_M, CLEAR_M)
	assert_lt(c.margin(-2.0, 3.5, 11.5), 0.0, "the bank inside the width")
	assert_gt(c.margin(-2.0, 4.5, 11.5), 0.0, "the bank beside the width stays")
	assert_gt(c.margin(-5.0, 3.5, 10.5), 0.0, "past the apron")
	assert_gt(c.margin(-2.0, 0.0, 9.0), 0.0, "ground below the apron's floor stays")


func test_the_apron_is_a_floor_with_a_retaining_wall_along_each_side_seen_from_both_sides() -> void:
	var aprons := TunnelApron.of(_bore(), _ground(3.0, 4.0), MAX_M, CLEAR_M)
	var a := StructureMesh.build(_bore(), PackedFloat32Array([15.0, 15.0]), Rect2(), Vector2.ZERO, aprons)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var floor_out := false
	var faces := {}
	var top := -INF
	for k in v.size():
		if v[k].x > -0.001:
			continue
		if is_equal_approx(v[k].x, -4.0) and is_equal_approx(v[k].y, 10.0) and n[k].y > 0.99:
			floor_out = true
		if absf(absf(v[k].z) - 4.0) < 0.001 and absf(n[k].z) > 0.99:
			faces["%d %d" % [signf(v[k].z), signf(n[k].z)]] = true
			if v[k].z > 0.0:
				top = maxf(top, v[k].y)
	assert_true(floor_out, "the floor reaches the apron's end")
	assert_eq(faces.size(), 4, "both walls, each faced both ways")
	assert_almost_eq(top, 12.25 + TunnelCut.WALL_M, 0.001, "1 m out, the bank side's wall stands a roof over the ground (12.25 m)")
