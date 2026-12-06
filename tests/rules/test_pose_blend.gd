extends GutTest
## PoseBlend: a rider pose between two physics ticks, for the frame the screen shows.


func test_ends_give_each_tick_exactly() -> void:
	var a := {"pelvis": Vector3(0, 1, 0), "spin": 0.0}
	var b := {"pelvis": Vector3(0, 1, -0.2), "spin": 2.0}
	assert_eq(PoseBlend.blend(a, b, 0.0), a)
	assert_eq(PoseBlend.blend(a, b, 1.0), b)


func test_points_and_numbers_move_in_a_straight_line() -> void:
	var out := PoseBlend.blend({"p": Vector3(0, 0, 0), "x": 1.0}, {"p": Vector3(2, 0, -4), "x": 3.0}, 0.25)
	assert_almost_eq(out.p, Vector3(0.5, 0, -1), Vector3.ONE * 1e-6)
	assert_almost_eq(out.x, 1.5, 1e-6)


func test_rotations_turn_evenly_and_stay_rotations() -> void:
	var a := Basis()
	var b := Basis(Vector3.RIGHT, 1.2)
	var mid: Basis = PoseBlend.blend({"r": a}, {"r": b}, 0.5).r
	assert_true(mid.is_equal_approx(Basis(Vector3.RIGHT, 0.6)), "half the turn")
	assert_almost_eq(mid.determinant(), 1.0, 1e-5)


func test_nested_bones_blend_too() -> void:
	var a := {"bones": {"pelvis": Basis(), "neck_01": Basis()}}
	var b := {"bones": {"pelvis": Basis(Vector3.UP, 0.4), "neck_01": Basis(Vector3.RIGHT, -0.2)}}
	var out := PoseBlend.blend(a, b, 0.5)
	assert_true((out.bones.pelvis as Basis).is_equal_approx(Basis(Vector3.UP, 0.2)))
	assert_true((out.bones.neck_01 as Basis).is_equal_approx(Basis(Vector3.RIGHT, -0.1)))


func test_a_key_new_this_tick_takes_its_value_and_an_empty_start_gives_the_tick() -> void:
	var b := {"p": Vector3.ONE, "new": Vector3(0, 2, 0)}
	assert_eq(PoseBlend.blend({"p": Vector3.ZERO}, b, 0.5).new, Vector3(0, 2, 0))
	assert_eq(PoseBlend.blend({}, b, 0.3), b)
