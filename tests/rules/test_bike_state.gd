extends GutTest
## Between physics ticks the picture shows the bike part way from the last tick to this one; the
## camera reads a state blended by the same fraction, so it never steps at 60 Hz or leads the bike.


func _pair() -> Array[BikeState]:
	var a := BikeState.at(0.0, 0.0, deg_to_rad(170.0), 8.0)
	a.lean = 0.1
	a.yaw_rate = 0.2
	a.steer = 0.3
	var b := BikeState.at(1.0, -2.0, deg_to_rad(-170.0), 10.0)
	b.lean = 0.3
	b.yaw_rate = 0.4
	b.steer = 0.5
	return [a, b]


func test_blend_ends_are_the_two_ticks() -> void:
	var p := _pair()
	assert_eq(BikeState.blend(p[0], p[1], 0.0).to_dict(), p[0].to_dict())
	assert_eq(BikeState.blend(p[0], p[1], 1.0).to_dict(), p[1].to_dict())


func test_blend_midway() -> void:
	var p := _pair()
	var m := BikeState.blend(p[0], p[1], 0.5)
	assert_almost_eq(m.x, 0.5, 1e-6)
	assert_almost_eq(m.z, -1.0, 1e-6)
	assert_almost_eq(m.speed, 9.0, 1e-6)
	assert_almost_eq(m.lean, 0.2, 1e-6)
	assert_almost_eq(m.yaw_rate, 0.3, 1e-6)
	assert_almost_eq(m.steer, 0.4, 1e-6)
	assert_almost_eq(absf(m.heading), PI, 1e-5, "heading turns the short way across south")


func test_blend_does_not_touch_its_inputs() -> void:
	var p := _pair()
	var before := p[0].to_dict()
	BikeState.blend(p[0], p[1], 0.5)
	assert_eq(p[0].to_dict(), before)
