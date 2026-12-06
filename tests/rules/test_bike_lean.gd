extends GutTest
## Lean steering must feel natural: nothing steps, nothing wobbles. A key press rolls the bike into
## the corner the way a rider does (roughly half a second to most of the lean), and a release or a
## quick S-bend is just as smooth. Rates are measured by finite differences of what the model
## outputs, so the test holds whatever the model keeps inside.

const DT := 1.0 / 60.0
const MAX_LEAN_RATE_STEP := 0.25  # rad/s per tick: lean rate builds over several ticks, never jumps
const MAX_YAW_STEP := 0.1  # rad/s per tick: yaw rate is continuous even on the bars at walking pace
const MAX_YAW_KINK := 0.012  # rad/s per tick per tick: once lean steers, yaw rate bends with no corners
const LEAN_STEERED_MS := 8.0
const OVERSHOOT_DEG := 0.3

var t: Tuning


func before_each() -> void:
	t = Tuning.new()


## Holds speed at v and feeds steer_at(tick) for the given seconds; returns lean and yaw rate per tick.
func _trace(v: float, steer_at: Callable, seconds: float, from: BikeState = null) -> Dictionary:
	var s := from if from != null else BikeState.at(0, 0, 0, v)
	var lean: Array[float] = [s.lean]
	var yaw: Array[float] = [s.yaw_rate]
	for i in int(round(seconds / DT)):
		s.speed = v
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, steer_at.call(i)), BikeGround.make(0.0), t, DT)
		lean.append(s.lean)
		yaw.append(s.yaw_rate)
	return {"lean": lean, "yaw": yaw, "state": s}


func _rates(xs: Array[float]) -> Array[float]:
	var out: Array[float] = []
	for i in range(1, xs.size()):
		out.append((xs[i] - xs[i - 1]) / DT)
	return out


func _max_step(xs: Array[float]) -> float:
	var worst := 0.0
	for i in range(1, xs.size()):
		worst = maxf(worst, absf(xs[i] - xs[i - 1]))
	return worst


func _max_kink(xs: Array[float]) -> float:
	var worst := 0.0
	for i in range(2, xs.size()):
		worst = maxf(worst, absf(xs[i] - 2.0 * xs[i - 1] + xs[i - 2]))
	return worst


func _seconds_to(xs: Array[float], fraction: float) -> float:
	var final := xs[-1]
	for i in xs.size():
		if absf(xs[i]) >= absf(final) * fraction:
			return i * DT
	return INF


func _assert_smooth(tr: Dictionary, label: String, v: float) -> void:
	var rate_step := _max_step(_rates(tr.lean))
	var yaw_step := _max_step(tr.yaw)
	var kink := _max_kink(tr.yaw)
	gut.p("%s: worst lean-rate step %.3f rad/s/tick, yaw step %.4f, yaw kink %.4f" % [label, rate_step, yaw_step, kink])
	assert_lt(rate_step, MAX_LEAN_RATE_STEP, "%s: lean rate never jumps" % label)
	assert_lt(yaw_step, MAX_YAW_STEP, "%s: yaw rate never jumps" % label)
	if v >= LEAN_STEERED_MS:
		assert_lt(kink, MAX_YAW_KINK, "%s: yaw rate has no corners" % label)


func _step_right(_i: int) -> float:
	return 1.0


func test_a_held_key_rolls_in_smoothly_at_every_speed() -> void:
	for v in [3.0, 8.0, 12.0, 17.0]:
		_assert_smooth(_trace(v, _step_right, 2.5), "step at %.0f m/s" % v, v)


func test_a_held_key_never_leans_past_where_it_settles() -> void:
	for v in [3.0, 8.0, 12.0, 17.0]:
		var tr := _trace(v, _step_right, 3.0)
		var peak := 0.0
		for x in tr.lean:
			peak = maxf(peak, absf(x))
		assert_lt(rad_to_deg(peak - absf(tr.lean[-1])), OVERSHOOT_DEG, "no overshoot at %.0f m/s" % v)
		assert_lte(rad_to_deg(peak), t.max_lean_deg + 0.01)


func test_rolling_into_a_corner_takes_about_half_a_second() -> void:
	for v in [8.0, 15.0]:
		var tr := _trace(v, _step_right, 3.0)
		var t90 := _seconds_to(tr.lean, 0.9)
		var peak_rate := 0.0
		for r in _rates(tr.lean):
			peak_rate = maxf(peak_rate, absf(r))
		gut.p("%.0f m/s: 90%% lean (%.1f deg) in %.2f s, peak lean rate %.0f deg/s" % [v, rad_to_deg(tr.lean[-1]), t90, rad_to_deg(peak_rate)])
		assert_between(t90, 0.4, 0.8, "time to 90%% lean at %.0f m/s" % v)
		assert_lt(rad_to_deg(peak_rate), 90.0, "peak lean rate at %.0f m/s" % v)


func test_a_held_key_settles_within_a_second_and_a_quarter() -> void:
	var tr := _trace(10.0, _step_right, 3.0)
	var final: float = tr.lean[-1]
	var settle := int(1.25 / DT)
	for i in range(settle, tr.lean.size()):
		assert_almost_eq(tr.lean[i], final, absf(final) * 0.02)


func test_release_stands_the_bike_up_smoothly() -> void:
	var turning := _trace(12.0, _step_right, 2.0)
	var tr := _trace(12.0, func(_i: int) -> float: return 0.0, 2.0, turning.state)
	_assert_smooth(tr, "release", 12.0)
	var peak_wrong_side := 0.0
	for x in tr.lean:
		peak_wrong_side = maxf(peak_wrong_side, -x)
	assert_lt(rad_to_deg(peak_wrong_side), OVERSHOOT_DEG, "stands up without swinging past upright")


func test_a_quick_s_bend_flick_is_smooth_and_stays_inside_max_lean() -> void:
	var flick := func(i: int) -> float:
		if i < 21:
			return 1.0
		return -1.0 if i < 42 else 0.0
	var tr := _trace(10.0, flick, 3.0)
	_assert_smooth(tr, "flick", 10.0)
	var peak := 0.0
	for x in tr.lean:
		peak = maxf(peak, absf(x))
	assert_lte(rad_to_deg(peak), t.max_lean_deg + 0.01)
	assert_lt(rad_to_deg(absf(tr.lean[-1])), 0.5, "upright again 2.3 s after letting go")


func test_speed_sweeping_through_the_low_speed_blend_never_steps_the_turn() -> void:
	t.grip_mu = 1.4  # this is about the steering law, not grip
	var s := BikeState.new()
	var worst := 0.0
	var last_radius := 0.0
	var prev_yaw := 0.0
	for i in 720:  # 0 to 12 m/s over 12 s with the key held
		var v := i * DT
		s.speed = v
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0), BikeGround.make(0.0), t, DT)
		if i > 30:
			worst = maxf(worst, absf(s.yaw_rate - prev_yaw))
			var radius := v / maxf(absf(s.yaw_rate), 0.0001)
			assert_gt(radius, last_radius * 0.98, "turn radius widens smoothly with speed (%.2f m/s)" % v)
			last_radius = radius
		prev_yaw = s.yaw_rate
	gut.p("worst yaw-rate change per tick across the blend: %.4f rad/s" % worst)
	assert_lt(worst, 0.02)


func test_an_analog_stick_steers_in_proportion() -> void:
	var half := _trace(12.0, func(_i: int) -> float: return 0.5, 3.0)  # keys never give 0.5: a stick
	var full := _trace(12.0, _step_right, 3.0)
	assert_almost_eq(half.lean[-1], full.lean[-1] * 0.5, deg_to_rad(0.5))


func _first_ticks(steer: float, device: BikeInput.Device, v: float, ticks: int) -> BikeState:
	var s := BikeState.at(0, 0, 0, v)
	for i in ticks:
		s.speed = v
		s = BikeModel.step(s, BikeInput.make(0.0, 0.0, steer, device), BikeGround.make(0.0), t, DT)
	return s


func test_nearly_the_same_stick_reading_gives_nearly_the_same_response() -> void:
	for v in [0.0, 10.0]:
		for ticks in [1, 5, 30]:
			var a := _first_ticks(0.999, BikeInput.Device.STICK, v, ticks)
			var b := _first_ticks(1.0, BikeInput.Device.STICK, v, ticks)
			assert_almost_eq(a.steer, b.steer * 0.999, 0.0005, "steer after %d ticks at %.0f m/s" % [ticks, v])
			assert_almost_eq(a.yaw_rate, b.yaw_rate, absf(b.yaw_rate) * 0.003 + 0.0001, "yaw after %d ticks at %.0f m/s" % [ticks, v])


func test_a_slammed_stick_cannot_step_the_pivot_or_the_lean_target() -> void:
	for v in [0.0, 3.0, 10.0]:
		var s := BikeState.at(0, 0, 0, v)
		var worst_yaw := 0.0
		var worst_steer := 0.0
		for i in 60:
			s.speed = v
			var before := s
			s = BikeModel.step(s, BikeInput.make(0.0, 0.0, 1.0, BikeInput.Device.STICK), BikeGround.make(0.0), t, DT)
			worst_yaw = maxf(worst_yaw, absf(s.yaw_rate - before.yaw_rate))
			worst_steer = maxf(worst_steer, absf(s.steer - before.steer))
		assert_lt(worst_yaw, MAX_YAW_STEP, "yaw at %.0f m/s" % v)
		assert_lt(worst_steer, 0.25, "the smoothed bars never jump a quarter of the way in a tick (%.0f m/s)" % v)


func test_the_stick_filter_is_lighter_than_the_keys() -> void:
	var stick := _first_ticks(1.0, BikeInput.Device.STICK, 10.0, 10)
	var keys := _first_ticks(1.0, BikeInput.Device.KEYS, 10.0, 10)
	assert_gt(stick.steer, keys.steer)
