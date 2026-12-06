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


func test_look_around_keys() -> void:
	assert_true(_has_key("glance_left", KEY_Q) and _has_key("glance_right", KEY_E), "Q and E glance over a shoulder")
	assert_true(_has_key("look_behind", KEY_B), "B looks behind")
	assert_true(_has_key("view_next", KEY_V), "V steps the views")


func test_look_around_controller() -> void:
	assert_true(_has_axis("look_left", JOY_AXIS_RIGHT_X, -1.0) and _has_axis("look_right", JOY_AXIS_RIGHT_X, 1.0), "right stick looks left and right")
	assert_true(_has_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0) and _has_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0), "right stick looks up and down")
	assert_true(_has_button("look_behind", JOY_BUTTON_RIGHT_STICK), "clicking the right stick looks behind")
	assert_true(_has_button("view_next", JOY_BUTTON_LEFT_SHOULDER))
	for action in ["glance_left", "glance_right", "look_behind", "view_next", "look_left", "look_right", "look_up", "look_down"]:
		for e in InputMap.action_get_events(action):
			if e is InputEventJoypadButton or e is InputEventJoypadMotion:
				assert_eq(e.device, -1, action)


func test_no_key_or_button_asks_for_two_things() -> void:
	var seen := {}
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_") or String(action).begins_with("spatial_editor"):
			continue
		for e in InputMap.action_get_events(action):
			var id := ""
			if e is InputEventKey:
				id = "key %d" % e.physical_keycode
			elif e is InputEventJoypadButton:
				id = "button %d" % e.button_index
			if id != "":
				assert_false(seen.has(id) and seen[id] != action, "%s is both %s and %s" % [id, seen.get(id), action])
				seen[id] = action


func test_triggers_are_analog() -> void:
	var half := InputEventJoypadMotion.new()
	half.axis = JOY_AXIS_TRIGGER_RIGHT
	half.axis_value = 0.6
	Input.parse_input_event(half)
	Input.flush_buffered_events()
	var pedal := Input.get_action_strength("pedal")
	assert_between(pedal, 0.3, 0.7, "a partly pulled right trigger is a partial pedal, not all or nothing")
	half.axis_value = 0.0
	Input.parse_input_event(half)
	Input.flush_buffered_events()
	var brake := InputEventJoypadMotion.new()
	brake.axis = JOY_AXIS_TRIGGER_LEFT
	brake.axis_value = 0.9
	Input.parse_input_event(brake)
	Input.flush_buffered_events()
	assert_between(Input.get_action_strength("brake"), 0.5, 1.0, "left trigger brakes by how far it is pulled")
	brake.axis_value = 0.0
	Input.parse_input_event(brake)
	Input.flush_buffered_events()
