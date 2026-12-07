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
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, steer, BikeInput.Device.STICK), BikeGround.make(0.0), t, dt)
		worst = maxf(worst, r.nearest_road(s.x, s.z).dist)
	assert_gt(s.z, 60.0, "came out of the corner heading south")
	gut.p("worst distance from the line: %.2f m" % worst)
	assert_lt(worst, 1.2)


func test_as_keys_is_bang_bang_with_hysteresis() -> void:
	assert_eq(Autopilot.as_keys(0.8, 0.0), 1.0)
	assert_eq(Autopilot.as_keys(-0.8, 0.0), -1.0)
	assert_eq(Autopilot.as_keys(0.03, 1.0), 0.0, "lets go when little steer is needed")
	assert_eq(Autopilot.as_keys(0.12, 0.0), 0.0, "a small ask does not start a press")
	assert_eq(Autopilot.as_keys(0.12, 1.0), 1.0, "but keeps one held")
	assert_eq(Autopilot.as_keys(-0.12, 1.0), 0.0, "never holds the wrong key")


## A keyboard player: only full left, full right or nothing, pressed and released by feel.
func test_on_keys_it_holds_the_corner_and_the_bike_stays_smooth() -> void:
	var r := _route(true)
	var s := BikeState.at(300.0, 0.0, PI / 2.0, 8.0)
	var progress := -1.0
	var held := 0.0
	var worst_off := 0.0
	var worst_rate_step := 0.0
	var worst_yaw_step := 0.0
	var last_rate := 0.0
	var presses := 0
	var dt := 1.0 / 60.0
	for i in 60 * 22:
		var d := Autopilot.decide(s, r, t, progress, dt)
		progress = d.progress
		var key := Autopilot.as_keys(d.steer, held)
		if key != held and key != 0.0:
			presses += 1
		held = key
		var before := s
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, key, BikeInput.Device.KEYS), BikeGround.make(0.0), t, dt)
		var rate := (s.lean - before.lean) / dt
		if i > 0:
			worst_rate_step = maxf(worst_rate_step, absf(rate - last_rate))
		last_rate = rate
		worst_yaw_step = maxf(worst_yaw_step, absf(s.yaw_rate - before.yaw_rate))
		worst_off = maxf(worst_off, r.nearest_road(s.x, s.z).dist)
	gut.p("keys: worst off %.2f m, %d presses, lean-rate step %.3f, yaw step %.4f" % [worst_off, presses, worst_rate_step, worst_yaw_step])
	assert_gt(s.z, 60.0, "came out of the corner heading south")
	assert_lt(worst_off, 2.5, "inside the 3 m half-width road")
	assert_gt(presses, 2, "really steered with taps")
	assert_lt(worst_rate_step, 0.25, "lean rate never jumps")
	assert_lt(worst_yaw_step, 0.1, "yaw rate never jumps")


## A ride that must hold a speed (down a steep street): above the cap it brakes and stops pedaling.
func test_over_a_speed_cap_it_brakes_and_stops_pedaling() -> void:
	var s := BikeState.at(100.0, 0.0, PI / 2.0, 9.0)
	var d := Autopilot.decide(s, _route(false), t, -1.0, 0.0, 8.0)
	assert_eq(d.brake, 1.0)
	assert_eq(d.pedal, 0.0)


func test_under_a_speed_cap_it_rides_as_usual() -> void:
	var s := BikeState.at(100.0, 0.0, PI / 2.0, 6.0)
	var d := Autopilot.decide(s, _route(false), t, -1.0, 0.0, 8.0)
	assert_eq(d.brake, 0.0)
	assert_gt(d.pedal, 0.5)


## West along z 0 to x 0, then a hairpin with no radius (as OpenStreetMap draws a ramp's switchback)
## back south-east, 140 degrees, then on south-east for 60 m. Points 3 m apart.
func _hairpin() -> Route:
	var pts: Array = []
	for i in range(30, 0, -1):
		pts.append([i * 3.0, 0, 0])
	pts.append([0.0, 0, 0])
	var out := Vector2(sin(deg_to_rad(140.0)), -cos(deg_to_rad(140.0)))  # heading 140 degrees: south-east
	for j in range(1, 21):
		pts.append([out.x * 3.0 * j, 0, out.y * 3.0 * j])
	var cum: Array = [0.0]
	for i in range(1, pts.size()):
		cum.append(cum[-1] + Vector2(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2]).length())
	var road := {"id": "r", "name": "r", "kind": "x", "width_m": 6.6, "surface": "asphalt", "points": pts}
	return Route.from_data([road], {"points": pts, "cum_dist": cum}, [], Rect2(-200, -200, 400, 400))


## The Golden Gate Bridge approach's switchback as OpenStreetMap draws it (ways 8915322, 775551120 and
## 25822538, ridden toward the Presidio): west into a corner with no radius, then back north-east
## along a leg that runs within a few meters of the first.
func _switchback() -> Route:
	var xz := [[-875.9, -994.0], [-878.3, -994.4], [-880.8, -994.0], [-883.1, -992.8], [-885.8, -991.2], [-888.5, -989.7], [-891.0, -988.5],
		[-893.5, -987.4], [-896.1, -986.2], [-898.8, -985.1], [-901.7, -984.1], [-904.6, -983.1], [-907.5, -982.6], [-911.1, -982.6],
		[-908.8, -984.1], [-906.6, -985.6], [-904.4, -987.3], [-902.2, -989.1], [-899.1, -991.6], [-896.0, -994.2], [-892.9, -996.8],
		[-889.8, -999.3], [-886.8, -1001.9], [-884.5, -1003.6], [-882.2, -1005.3], [-880.0, -1006.8], [-877.8, -1008.2]]
	var pts: Array = xz.map(func(p: Array) -> Array: return [p[0], 0.0, p[1]])
	var cum: Array = [0.0]
	for i in range(1, pts.size()):
		cum.append(cum[-1] + Vector2(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2]).length())
	var road := {"id": "r", "name": "r", "kind": "cycleway", "width_m": 6.6, "surface": "asphalt", "points": pts}
	return Route.from_data([road], {"points": pts, "cum_dist": cum}, [], Rect2(-1100, -1100, 400, 400))


func test_it_holds_its_line_through_the_bridge_approach_switchback() -> void:
	var r := _switchback()
	var s := BikeState.at(-885.8, -991.2, deg_to_rad(-62.0), 20.0 / 3.6)
	var progress := -1.0
	var worst := 0.0
	var dt := 1.0 / 60.0
	for i in 60 * 15:
		var d := Autopilot.decide(s, r, t, progress, dt)
		progress = d.progress
		var steer := BikeInput.shape_stick(BikeInput.stick_for(d.steer, t), t)
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, steer, BikeInput.Device.STICK), BikeGround.make(0.0), t, dt)
		if progress < r.length() - 15.0:
			worst = maxf(worst, r.nearest_road(s.x, s.z).dist)
	gut.p("switchback: worst distance from the line %.2f m" % worst)
	assert_gt(s.x, -890.0, "came out heading north-east")
	assert_lt(worst, 3.3, "inside the 6.6 m path")


## A ramp's switchback taken from 20 km/h: through the corner and out of it the rider stays on the
## 6.6 m path (the presidio tunnel ramp and the bridge approach ran wide at low speed).
func test_it_holds_its_line_through_a_hairpin_with_no_radius() -> void:
	var r := _hairpin()
	var s := BikeState.at(80.0, 0.0, -PI / 2.0, 20.0 / 3.6)
	var progress := -1.0
	var worst := 0.0
	var dt := 1.0 / 60.0
	for i in 60 * 20:
		var d := Autopilot.decide(s, r, t, progress, dt)
		progress = d.progress
		var steer := BikeInput.shape_stick(BikeInput.stick_for(d.steer, t), t)
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, steer, BikeInput.Device.STICK), BikeGround.make(-0.05), t, dt)
		if progress < r.length() - 15.0:
			worst = maxf(worst, r.nearest_road(s.x, s.z).dist)
	gut.p("hairpin: worst distance from the line %.2f m" % worst)
	assert_gt(s.z, 30.0, "came out of the hairpin heading south-east")
	assert_lt(worst, 3.3, "inside the 6.6 m path")


## The Presidio lap at 6123 m as ridden: north-east, a corner with no radius onto a 3.3 m one-way
## street (way 535325240) heading east, and 13 m on another onto a street heading south, downhill.
## On keys the rider cut inside both corners, 1.9 m from the line of a street 1.65 m half wide.
func _narrow_corners() -> Route:
	var xz := [[365.6, 673.4], [368.2, 676.9], [370.8, 680.4], [373.4, 683.9], [375.9, 687.4], [378.5, 690.9], [381.1, 694.4],
		[383.7, 697.9], [386.3, 701.4], [388.8, 704.9], [390.8, 707.6], [392.8, 710.4], [394.7, 713.2], [398.3, 713.2],
		[401.9, 713.1], [404.9, 711.7], [407.9, 710.3], [407.5, 706.6], [407.1, 702.9], [406.8, 699.1], [406.4, 695.6],
		[406.1, 692.1], [405.7, 688.6], [405.4, 685.2], [405.4, 681.3], [405.3, 677.4], [405.3, 673.5]]
	var pts: Array = xz.map(func(p: Array) -> Array: return [p[0], 0.0, p[1]])
	var cum: Array = [0.0]
	for i in range(1, pts.size()):
		cum.append(cum[-1] + Vector2(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2]).length())
	var road := {"id": "r", "name": "r", "kind": "tertiary", "width_m": 3.3, "surface": "asphalt", "points": pts}
	return Route.from_data([road], {"points": pts, "cum_dist": cum}, [], Rect2(200, 500, 400, 400))


func test_on_keys_it_keeps_to_a_narrow_street_through_two_close_corners() -> void:
	var r := _narrow_corners()
	var s := BikeState.at(378.5, 690.9, atan2(2.6, -3.5), 30.0 / 3.6)
	var progress := -1.0
	var held := 0.0
	var worst := 0.0
	var dt := 1.0 / 60.0
	var corner_from := 45.0  # route meters: from just before the first corner
	var corner_to := 65.0  # to the end of the 3.3 m street
	for i in 60 * 12:
		var d := Autopilot.decide(s, r, t, progress, dt)
		progress = d.progress
		held = Autopilot.as_keys(d.steer, held)
		s = BikeModel.step(s, BikeInput.make(t.steady_watts * d.pedal, d.brake, held, BikeInput.Device.KEYS), BikeGround.make(-0.15), t, dt)
		if progress > corner_from and progress < corner_to:
			worst = maxf(worst, r.nearest_road(s.x, s.z).dist)
	gut.p("narrow corners on keys: worst distance from the line %.2f m" % worst)
	assert_lt(s.z, 685.0, "came out heading south")
	assert_lt(worst, 1.65 + 0.3, "on the 3.3 m street (its half width and the body's)")
