extends GutTest
## The look-around camera's rules: mouse and stick swing the view, it holds a moment and eases back
## behind the bike through a spring, shoulder glances and looking behind are targets, the views blend
## and nothing ever snaps. The picture and the rider's head follow these numbers.

const DT := 1.0 / 60.0

var t := Tuning.new()
var look: LookAround


func before_each() -> void:
	look = LookAround.new(t)


func _biggest(v: Vector3) -> float:
	return maxf(maxf(absf(v.x), absf(v.y)), absf(v.z))


func _run(seconds: float, stick := Vector2.ZERO, glance := 0.0, behind := false) -> void:
	for i in roundi(seconds / DT):
		look.step(DT, stick, glance, behind)


## Runs for seconds and returns the largest change of yaw, pitch or the view blend in one frame.
func _worst_step(seconds: float, stick := Vector2.ZERO, glance := 0.0, behind := false) -> float:
	var worst := 0.0
	for i in roundi(seconds / DT):
		var before := Vector3(look.yaw(), look.pitch(), look.frame_offset().length())
		look.step(DT, stick, glance, behind)
		var now := Vector3(look.yaw(), look.pitch(), look.frame_offset().length())
		worst = maxf(worst, _biggest(now - before))
	return worst


func test_untouched_leaves_everything_at_exactly_zero() -> void:
	_run(5.0)
	assert_eq(look.yaw(), 0.0)
	assert_eq(look.pitch(), 0.0)
	assert_eq(look.frame_offset(), Vector3.ZERO, "the chase view adds nothing to the chase numbers")
	assert_eq(look.rigidity(), 0.0)
	assert_eq(look.fov_add_deg(), 0.0)
	assert_eq(look.view, LookAround.View.CHASE)


func test_mouse_look_follows_without_a_jump_and_lands_on_the_ask() -> void:
	look.look_by(1.0, 0.0)
	look.step(DT)
	assert_lt(look.yaw(), 0.2, "even a whole radian of mouse in one frame is not met in one frame")
	_run(0.5)
	assert_almost_eq(look.yaw(), 1.0, 0.01)


func test_pitch_stays_within_its_limits_but_yaw_goes_fully_around() -> void:
	look.look_by(0.0, 5.0)
	_run(0.5)
	assert_almost_eq(look.pitch(), deg_to_rad(t.look_pitch_up_deg), 0.01)
	look.look_by(0.0, -10.0)
	_run(0.5)
	assert_almost_eq(look.pitch(), -deg_to_rad(t.look_pitch_down_deg), 0.01)
	look.look_by(2.0 * PI + 0.5, 0.0)
	_run(0.5)
	assert_gt(look.yaw(), PI, "all the way around and a bit more")


func test_stick_turns_the_view_at_the_tuned_rate() -> void:
	_run(0.5, Vector2(1.0, 0.0))
	var turned := look.yaw()
	assert_almost_eq(turned, deg_to_rad(t.look_stick_dps) * 0.5, deg_to_rad(t.look_stick_dps) * 0.12, "the view trails the aim by the follow lag")
	_run(0.5, Vector2(0.0, 1.0))
	assert_gt(look.pitch(), 0.0, "stick up looks up")


func test_after_a_hold_the_view_eases_back_without_overshoot() -> void:
	look.look_by(1.2, 0.3)
	_run(t.look_hold_s * 0.8)
	assert_almost_eq(look.yaw(), 1.2, 0.01, "still looking during the hold")
	_run(t.look_hold_s)
	var last := look.yaw()
	for i in int(5.0 / DT):
		look.step(DT)
		assert_lte(look.yaw(), last + 1e-9, "only ever moves back")
		assert_gte(look.yaw(), -1e-9, "never swings past behind the bike")
		last = look.yaw()
	assert_lt(absf(look.yaw()), deg_to_rad(0.1))
	assert_lt(absf(look.pitch()), deg_to_rad(0.1))


func test_new_input_during_the_hold_restarts_it() -> void:
	look.look_by(1.0, 0.0)
	_run(t.look_hold_s * 0.9)
	look.look_by(0.1, 0.0)
	_run(t.look_hold_s * 0.9)
	assert_almost_eq(look.yaw(), 1.1, 0.01)


func test_a_sweep_past_one_turn_comes_back_the_short_way() -> void:
	look.look_by(1.5 * TAU, 0.0)
	_run(0.8)
	_run(t.look_hold_s + 0.1)
	assert_lte(absf(look.yaw()), PI + 1e-6, "unwound, so the way back is at most half a turn")
	_run(5.0)
	assert_lt(absf(look.yaw()), deg_to_rad(0.1))


func test_glance_goes_to_its_angle_and_back_while_nothing_snaps() -> void:
	var worst := _worst_step(1.0, Vector2.ZERO, -1.0)
	assert_almost_eq(look.yaw(), -deg_to_rad(t.look_glance_deg), 0.02, "left shoulder")
	assert_lt(worst, deg_to_rad(t.look_glance_deg) * 0.1, "never a jump")
	worst = maxf(worst, _worst_step(2.0))
	assert_lt(absf(look.yaw()), deg_to_rad(0.5), "released: back behind the bike")
	assert_lt(worst, deg_to_rad(t.look_glance_deg) * 0.1)
	_run(1.0, Vector2.ZERO, 1.0)
	assert_almost_eq(look.yaw(), deg_to_rad(t.look_glance_deg), 0.02, "right shoulder")


func test_glance_angle_suits_a_shoulder_check() -> void:
	assert_between(t.look_glance_deg, 100.0, 120.0)


func test_glance_replaces_a_mouse_look_and_does_not_bring_it_back() -> void:
	look.look_by(0.6, 0.2)
	_run(0.5)
	_run(1.0, Vector2.ZERO, 1.0)
	_run(3.0)
	assert_lt(absf(look.yaw()), deg_to_rad(0.5), "released from the glance, the old mouse look is gone")
	assert_lt(absf(look.pitch()), deg_to_rad(0.5))


func test_glance_comes_back_faster_than_a_mouse_look() -> void:
	_run(1.5, Vector2.ZERO, 1.0)
	_run(1.0)
	var after_glance := absf(look.yaw())
	look.look_by(deg_to_rad(t.look_glance_deg), 0.0)
	_run(t.look_hold_s + 1.0)
	assert_lt(after_glance, absf(look.yaw()), "a glance is brief; a mouse look takes its time")


func test_behind_goes_to_half_a_turn_on_the_side_it_was_already_looking() -> void:
	look.look_by(-0.4, 0.0)
	_run(0.5)
	var worst := _worst_step(2.0, Vector2.ZERO, 0.0, true)
	assert_almost_eq(look.yaw(), -PI, 0.02)
	assert_lt(worst, 0.2, "half a turn, never a cut")
	worst = _worst_step(4.0)
	assert_lt(worst, 0.2, "and half a turn back, never a cut")
	assert_lt(absf(look.yaw()), deg_to_rad(0.5))


func test_behind_from_straight_ahead_goes_to_the_right() -> void:
	_run(2.0, Vector2.ZERO, 0.0, true)
	assert_almost_eq(look.yaw(), PI, 0.02)


func test_views_step_in_a_cycle() -> void:
	assert_eq(look.view, LookAround.View.CHASE)
	look.next_view()
	assert_eq(look.view, LookAround.View.CLOSE)
	look.next_view()
	assert_eq(look.view, LookAround.View.BARS)
	look.next_view()
	assert_eq(look.view, LookAround.View.CHASE)


func test_a_view_change_eases_to_the_new_numbers() -> void:
	look.next_view()
	var worst := _worst_step(0.05)
	assert_lt(worst, 0.05, "the first frames barely move")
	worst = maxf(worst, _worst_step(t.view_settle_s * 3.0))
	assert_lt(worst, 0.1)
	var want := Vector3(t.view_close_distance_m - t.cam_distance_m, t.view_close_height_m - t.cam_height_m, t.view_close_look_height_m - t.cam_look_height_m)
	assert_almost_eq(look.frame_offset(), want, Vector3.ONE * 0.005)
	assert_almost_eq(look.fov_add_deg(), t.view_close_fov_add_deg, 0.05)
	assert_lt(look.rigidity(), 0.001, "the close view still trails the bike like the chase view")


func test_the_bars_view_sits_on_the_bike_ahead_of_the_chase_camera() -> void:
	look.next_view()
	look.next_view()
	_run(t.view_settle_s * 3.0)
	assert_almost_eq(t.cam_distance_m + look.frame_offset().x, -t.view_bars_ahead_m, 0.005, "negative distance: ahead of the bike's middle")
	assert_almost_eq(t.cam_height_m + look.frame_offset().y, t.view_bars_height_m, 0.005)
	assert_almost_eq(look.rigidity(), 1.0, 0.005, "fixed to the bike: no follow lag")
	var aim_height := t.cam_look_height_m + look.frame_offset().z
	var down := rad_to_deg(atan2(t.view_bars_height_m - aim_height, LookAround.AIM_DISTANCE_M))
	assert_almost_eq(down, t.view_bars_pitch_down_deg, 0.1, "looks down at the hands and wheel by the tuned angle")


func test_going_round_the_views_returns_to_exactly_the_chase_numbers_in_the_limit() -> void:
	for i in 3:
		look.next_view()
		_run(t.view_settle_s * 3.0)
	assert_almost_eq(look.frame_offset(), Vector3.ZERO, Vector3.ONE * 0.005)
	assert_almost_eq(look.rigidity(), 0.0, 0.005)


func test_changing_view_mid_glance_still_never_jumps() -> void:
	var worst := 0.0
	for i in 240:
		if i % 60 == 20:
			look.next_view()
		var before := Vector3(look.yaw(), look.pitch(), look.frame_offset().length())
		look.step(DT, Vector2.ZERO, 1.0 if (i / 40) % 2 == 0 else 0.0)
		var now := Vector3(look.yaw(), look.pitch(), look.frame_offset().length())
		worst = maxf(worst, _biggest(now - before))
	assert_lt(worst, 0.25)


func test_head_follows_the_view_within_its_limits() -> void:
	var small := LookAround.head_gaze(deg_to_rad(40.0), deg_to_rad(10.0), t)
	assert_almost_eq(small.x, deg_to_rad(40.0), 1e-6)
	assert_almost_eq(small.y, deg_to_rad(10.0), 1e-6)
	var behind := LookAround.head_gaze(PI, 0.0, t)
	assert_almost_eq(behind.x, deg_to_rad(t.head_look_yaw_max_deg), 1e-6, "no neck turns past its limit")
	assert_lte(t.head_look_yaw_max_deg, 110.0, "believable for head, neck and upper back together")
	var left := LookAround.head_gaze(-PI, 0.0, t)
	assert_almost_eq(left.x, -deg_to_rad(t.head_look_yaw_max_deg), 1e-6)
	var up := LookAround.head_gaze(0.0, 2.0, t)
	assert_almost_eq(up.y, deg_to_rad(t.head_look_pitch_up_deg), 1e-6)
	var down := LookAround.head_gaze(0.0, -2.0, t)
	assert_almost_eq(down.y, -deg_to_rad(t.head_look_pitch_down_deg), 1e-6)


func test_head_gaze_is_zero_when_the_view_is_straight() -> void:
	assert_eq(LookAround.head_gaze(0.0, 0.0, t), Vector2.ZERO)


func test_head_turn_is_shared_between_head_neck_and_upper_back() -> void:
	var s := LookAround.head_shares(t)
	assert_almost_eq(s.head + s.neck + s.spine, 1.0, 1e-6)
	assert_gt(s.head, s.neck, "the head does most of it")
	assert_gt(s.neck, s.spine)
	assert_gt(s.spine, 0.0)


func test_a_view_fixed_to_the_bike_moves_its_eye_into_the_head_as_it_turns() -> void:
	assert_eq(LookAround.eye_share(PI, 0.0, t), 0.0, "a chase view orbits at full distance")
	assert_eq(LookAround.eye_share(0.0, 1.0, t), 0.0, "looking ahead from the bars: where it is")
	assert_eq(LookAround.eye_share(PI, 1.0, t), 1.0, "looking behind from the bars: from the eyes")
	var mid := LookAround.eye_share(deg_to_rad(t.look_collapse_deg) * 0.5, 1.0, t)
	assert_between(mid, 0.1, 0.9)
	assert_eq(LookAround.eye_share(-deg_to_rad(t.look_collapse_deg) * 0.5, 1.0, t), mid, "left and right alike")
