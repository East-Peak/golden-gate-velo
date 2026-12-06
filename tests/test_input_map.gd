extends GutTest
## The bindings in project.godot: keyboard and a standard game controller both ride the bike.


func _has_key(action: String, code: Key) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and e.physical_keycode == code:
			return true
	return false


func _has_axis(action: String, axis: JoyAxis, sign_: float) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and e.axis == axis and signf(e.axis_value) == sign_:
			return true
	return false


func _has_button(action: String, button: JoyButton) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == button:
			return true
	return false


func test_keyboard() -> void:
	assert_true(_has_key("pedal", KEY_W) and _has_key("pedal", KEY_UP))
	assert_true(_has_key("brake", KEY_S) and _has_key("brake", KEY_DOWN), "S or Down brakes and walks back")
	assert_true(_has_key("steer_left", KEY_A) and _has_key("steer_left", KEY_LEFT))
	assert_true(_has_key("steer_right", KEY_D) and _has_key("steer_right", KEY_RIGHT))
	assert_true(_has_key("sprint", KEY_SHIFT))
	assert_true(_has_key("respawn", KEY_R))
	assert_true(_has_key("credits", KEY_C), "C opens the credits")


func test_controller() -> void:
	assert_true(_has_axis("steer_left", JOY_AXIS_LEFT_X, -1.0), "left stick steers left")
	assert_true(_has_axis("steer_right", JOY_AXIS_LEFT_X, 1.0), "left stick steers right")
	assert_true(_has_axis("pedal", JOY_AXIS_TRIGGER_RIGHT, 1.0), "right trigger pedals")
	assert_true(_has_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0), "left trigger brakes")
	assert_true(_has_button("sprint", JOY_BUTTON_RIGHT_SHOULDER) and _has_button("sprint", JOY_BUTTON_X), "a button sprints")
	assert_true(_has_button("respawn", JOY_BUTTON_Y), "a button respawns")


func test_controller_bindings_answer_any_controller() -> void:
	for action in ["pedal", "brake", "sprint", "steer_left", "steer_right", "respawn"]:
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton or e is InputEventJoypadMotion:
				assert_eq(e.device, -1, action)
