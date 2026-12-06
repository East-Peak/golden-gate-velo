extends GutTest

var t := Tuning.new()


## An east-running straight 400 m, then a 90-degree right turn (radius 12 m) to the south.
func _route(corner: bool) -> Route:
	var pts: Array = []
	for i in 134:
		pts.append([i * 3.0, 0, 0])
	if corner:
		for a in range(1, 19):
			var ang := deg_to_rad(a * 5.0)
			pts.append([400.0 + 12.0 * sin(ang), 0, 12.0 - 12.0 * cos(ang)])
		for j in range(1, 60):
			pts.append([412.0, 0, 12.0 + j * 3.0])
	var cum: Array = [0.0]
	for i in range(1, pts.size()):
		var d := Vector2(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2]).length()
		cum.append(cum[-1] + d)
	var road := {"id": "r", "name": "r", "kind": "x", "width_m": 6.0, "surface": "asphalt", "points": pts}
	var route := {"name": "r", "length_m": cum[-1], "climb_m": 0.0, "points": pts, "cum_dist": cum, "drops": []}
	return Route.from_data([road], route, [], Rect2(-100, -100, 1000, 1000))


func test_on_the_line_it_pedals_and_does_not_steer() -> void:
	var s := BikeState.at(100.0, 0.0, PI / 2.0, 8.0)
	var d := Autopilot.decide(s, _route(false), t)
	assert_gt(d.pedal, 0.5)
	assert_almost_eq(d.steer, 0.0, 0.05)
	assert_eq(d.brake, 0.0)


func test_off_to_the_left_of_the_line_steers_right() -> void:
	var s := BikeState.at(100.0, -3.0, PI / 2.0, 8.0)  # north of an eastbound line
	assert_gt(Autopilot.decide(s, _route(false), t).steer, 0.05)


func test_fast_into_a_tight_corner_brakes() -> void:
	var s := BikeState.at(385.0, 0.0, PI / 2.0, 16.0)
	assert_gt(Autopilot.decide(s, _route(true), t).brake, 0.5)


func test_slow_into_the_same_corner_does_not_brake() -> void:
	var s := BikeState.at(330.0, 0.0, PI / 2.0, 6.0)
	assert_eq(Autopilot.decide(s, _route(true), t).brake, 0.0)


func test_in_the_corner_it_steers_right() -> void:
	var s := BikeState.at(399.0, 0.0, PI / 2.0, 7.0)
	assert_gt(Autopilot.decide(s, _route(true), t).steer, 0.2)


func test_progress_does_not_jump_when_the_route_doubles_back() -> void:
	var r := _route(true)
	var s := BikeState.at(100.0, 0.0, PI / 2.0, 8.0)
	var d := Autopilot.decide(s, r, t, 250.0, 1.0 / 60.0)  # a stale hint far from the nearest point
	assert_almost_eq(d.progress, 250.1333, 0.01)
	var near := Autopilot.decide(s, r, t, 99.0, 1.0 / 60.0)
	assert_almost_eq(near.progress, 100.0, 0.5)


func test_it_follows_the_corner_closely_through_the_lean_lag() -> void:
	var r := _route(true)
	var s := BikeState.at(300.0, 0.0, PI / 2.0, 8.0)
	var progress := -1.0
	var worst := 0.0
	var dt := 1.0 / 60.0
	for i in 60 * 22:
		var d := Autopilot.decide(s, r, t, progress, dt)
		progress = d.progress
		var steer := BikeInput.shape_stick(BikeInput.stick_for(d.steer, t), t)
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, steer), BikeGround.make(0.0), t, dt)
		worst = maxf(worst, r.nearest_road(s.x, s.z).dist)
	assert_gt(s.z, 60.0, "came out of the corner heading south")
	gut.p("worst distance from the line: %.2f m" % worst)
	assert_lt(worst, 1.2)
