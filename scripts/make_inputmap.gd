extends SceneTree
## One-off generator for the [input] section of project.godot (run: godot --headless -s scripts/make_inputmap.gd).
## Kept so the bindings are reproducible; project.godot is the truth.


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e


func _button(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _init() -> void:
	var map := {
		"pedal": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0), _button(JOY_BUTTON_A)],
		"sprint": [_key(KEY_SHIFT), _button(JOY_BUTTON_RIGHT_SHOULDER)],
		"brake": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0), _button(JOY_BUTTON_B)],
		"steer_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"steer_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"respawn": [_key(KEY_R), _button(JOY_BUTTON_Y)],
		"tuning": [_key(KEY_T)],
		"drop_1": [_key(KEY_1)],
		"drop_2": [_key(KEY_2)],
		"drop_3": [_key(KEY_3)],
		"drop_4": [_key(KEY_4)],
		"drop_5": [_key(KEY_5)],
	}
	for action in map:
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": map[action]})
	ProjectSettings.set_setting("application/run/main_scene", "res://game/scenes/ride.tscn")
	ProjectSettings.set_setting("physics/common/physics_ticks_per_second", 60)
	ProjectSettings.set_setting("physics/common/physics_interpolation", true)
	ProjectSettings.set_setting("velodrome/place", "testhill")
	ProjectSettings.set_setting("display/window/size/viewport_width", 1440)
	ProjectSettings.set_setting("display/window/size/viewport_height", 900)
	ProjectSettings.set_setting("display/window/stretch/mode", "canvas_items")
	ProjectSettings.save()
	quit()
