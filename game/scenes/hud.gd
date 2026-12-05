class_name Hud
extends CanvasLayer
## Speed (big), watts, grade, sprint reserve, lap time and best. Small, quiet, legible. A controls
## hint shows once and fades.

const HINT_SECONDS := 8.0
const HINT_FADE_SECONDS := 2.0
const TEXT := Color(1, 1, 1, 0.92)
const SHADOW := Color(0, 0, 0, 0.55)

var _bike: BikeController
var _lap: LapTimer
var _speed: Label
var _watts: Label
var _grade: Label
var _lap_label: Label
var _hint: Label
var _bar_fill: ColorRect
var _bar_back: ColorRect
var sim_time: float = 0.0  # set by the ride each tick; lap times read from it
var _age := 0.0


func setup(bike: BikeController, lap: LapTimer) -> void:
	_bike = bike
	_lap = lap
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_speed = _label(root, 64, Vector2(28, -128), Control.PRESET_BOTTOM_LEFT)
	_watts = _label(root, 22, Vector2(32, -58), Control.PRESET_BOTTOM_LEFT)
	_grade = _label(root, 22, Vector2(150, -58), Control.PRESET_BOTTOM_LEFT)
	_bar_back = ColorRect.new()
	_bar_back.color = Color(0, 0, 0, 0.35)
	_bar_back.size = Vector2(180, 6)
	root.add_child(_bar_back)
	_bar_back.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bar_back.position += Vector2(34, -24)
	_bar_fill = ColorRect.new()
	_bar_fill.color = Color(0.95, 0.75, 0.2, 0.95)
	_bar_fill.size = Vector2(180, 6)
	_bar_back.add_child(_bar_fill)
	_lap_label = _label(root, 22, Vector2(-28, 20), Control.PRESET_TOP_RIGHT)
	_lap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint = _label(root, 18, Vector2(0, 24), Control.PRESET_CENTER_TOP)
	_hint.text = "W pedal    Shift sprint    S brake    A / D steer    R back to road    1-4 drop points    T tuning"


func _process(dt: float) -> void:
	_age += dt
	var s := _bike.state
	_speed.text = "%d" % roundi(s.speed * 3.6)
	_watts.text = "%d W" % roundi(_bike.power_w)
	_grade.text = "%+.1f %%" % (_bike.grade * 100.0)
	var fraction := _bike.rider.reserve_fraction()
	_bar_fill.size.x = 180.0 * fraction
	_bar_fill.color = Color(0.95, 0.75, 0.2, 0.95) if _bike.rider.sprint_available() else Color(0.7, 0.3, 0.25, 0.9)
	_lap_label.text = "lap  %s\nbest %s" % [_format(_lap.current_time(sim_time)), _format(_lap.best_lap) if _lap.laps > 0 else "--:--.-"]
	_hint.modulate.a = clampf((HINT_SECONDS + HINT_FADE_SECONDS - _age) / HINT_FADE_SECONDS, 0.0, 1.0)


func _label(parent: Control, size: int, offset: Vector2, preset: Control.LayoutPreset) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT)
	l.add_theme_color_override("font_shadow_color", SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	l.set_anchors_preset(preset)
	l.position += offset
	return l


static func _format(seconds: float) -> String:
	return "%d:%04.1f" % [int(seconds) / 60, fmod(seconds, 60.0)]
