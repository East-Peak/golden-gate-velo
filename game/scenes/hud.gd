class_name Hud
extends CanvasLayer
## Speed (big), watts, grade, sprint reserve, lap time and best. Small, quiet, legible. A controls
## hint shows once and fades; the OpenStreetMap credit sits small in the bottom-right corner.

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
	var corner := VBoxContainer.new()
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(corner)
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 28)
	corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_speed = _label(corner, 64)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	corner.add_child(row)
	_watts = _label(row, 22)
	_grade = _label(row, 22)
	_bar_back = ColorRect.new()
	_bar_back.color = Color(0, 0, 0, 0.35)
	_bar_back.custom_minimum_size = Vector2(180, 6)
	corner.add_child(_bar_back)
	_bar_fill = ColorRect.new()
	_bar_fill.color = Color(0.95, 0.75, 0.2, 0.95)
	_bar_fill.size = Vector2(180, 6)
	_bar_back.add_child(_bar_fill)
	_lap_label = _label(root, 22)
	_lap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lap_label.text = "lap  0:00.0\nbest --:--.-"
	_lap_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 28)
	_lap_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lap_label.visible = lap != null  # a place without a loop has no lap
	_hint = _label(root, 18)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.text = "W pedal    Shift sprint    S brake, then walk back    A / D lean to steer    R back to road    1-5 drop points    T tuning    C credits"
	_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 24)
	var osm := _label(root, 12)
	osm.text = Credits.OSM_LINE
	osm.modulate.a = 0.7
	osm.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 10)
	osm.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	osm.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _process(dt: float) -> void:
	_age += dt
	var s := _bike.state
	_speed.text = "%d" % roundi(absf(s.speed) * 3.6)  # walking back reads as walking pace
	_watts.text = "%d W" % roundi(_bike.power_w)
	_grade.text = "%+.1f %%" % (_bike.grade * 100.0)
	var fraction := _bike.rider.reserve_fraction()
	_bar_fill.size.x = 180.0 * fraction
	_bar_fill.color = Color(0.95, 0.75, 0.2, 0.95) if _bike.rider.sprint_available() else Color(0.7, 0.3, 0.25, 0.9)
	if _lap != null:
		_lap_label.text = "lap  %s\nbest %s" % ["void" if _lap.invalidated else _format(_lap.current_time(sim_time)), _format(_lap.best_lap) if _lap.laps > 0 else "--:--.-"]
	_hint.modulate.a = clampf((HINT_SECONDS + HINT_FADE_SECONDS - _age) / HINT_FADE_SECONDS, 0.0, 1.0)


func _label(parent: Control, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT)
	l.add_theme_color_override("font_shadow_color", SHADOW)
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


static func _format(seconds: float) -> String:
	return "%d:%04.1f" % [int(seconds) / 60, fmod(seconds, 60.0)]
