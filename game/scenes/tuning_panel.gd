class_name TuningPanel
extends PanelContainer
## A side strip generated from Tuning.specs(): groups become sections, ranges become sliders with a
## live value. Changes apply at once; the game keeps running behind it. Sliders and buttons never
## take keyboard focus, so riding keys keep working while the panel is open.

const WIDTH := 340.0
const QUICK := ["cam_height_m", "cam_fov_deg", "terrain_exaggeration"]
const EXPORT_NAME := "tuning-export.json"

var user_path := "user://tuning.json"
var _tuning: Tuning
var _rows := {}  # property name -> [HSlider, Label]
var _status: Label


func setup(tuning: Tuning) -> void:
	_tuning = tuning
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -WIDTH
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.08, 0.82)
	style.set_content_margin_all(10)
	style.content_margin_right = 20
	add_theme_stylebox_override("panel", style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = false
	add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	box.add_child(_buttons())
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_status.add_theme_font_size_override("font_size", 12)
	box.add_child(_status)
	_section(box, "Try first")
	for spec in _tuning.specs():
		if QUICK.has(spec.name):
			_row(box, spec)
	var group := ""
	for spec in _tuning.specs():
		if QUICK.has(spec.name):
			continue
		if spec.group != group:
			group = spec.group
			_section(box, group)
		_row(box, spec)


func toggle() -> void:
	visible = not visible
	release_riding_inputs()


## Forgets every held riding input, so nothing sticks across opening the panel or losing focus.
static func release_riding_inputs() -> void:
	for action in InputMap.get_actions():
		if not String(action).begins_with("ui_"):
			Input.action_release(action)


func export_path() -> String:
	if OS.has_feature("template"):
		return OS.get_user_data_dir().path_join(EXPORT_NAME)
	return ProjectSettings.globalize_path("res://" + EXPORT_NAME)


func _buttons() -> HBoxContainer:
	var row := HBoxContainer.new()
	for spec in [["Save", _save], ["Reset", _reset], ["Export", _export]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(spec[1])
		row.add_child(b)
	return row


func _section(box: VBoxContainer, title: String) -> void:
	var l := Label.new()
	l.text = title.to_upper()
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.95, 0.75, 0.3))
	box.add_child(Control.new())
	box.add_child(l)


func _row(box: VBoxContainer, spec: Dictionary) -> void:
	var top := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = String(spec.name).replace("_", " ")
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	var value_label := Label.new()
	value_label.add_theme_font_size_override("font_size", 13)
	top.add_child(value_label)
	box.add_child(top)
	var slider := HSlider.new()
	slider.min_value = spec.min
	slider.max_value = spec.max
	slider.step = spec.step
	slider.focus_mode = Control.FOCUS_NONE
	slider.set_value_no_signal(_tuning.get(spec.name))
	slider.value_changed.connect(func(v: float) -> void:
		_tuning.set(spec.name, v)
		_tuning.emit_changed()
		value_label.text = _format(v, spec.step)
	)
	box.add_child(slider)
	value_label.text = _format(slider.value, spec.step)
	_rows[spec.name] = [slider, value_label, spec.step]


func _refresh() -> void:
	for prop in _rows:
		var row: Array = _rows[prop]
		row[0].set_value_no_signal(_tuning.get(prop))
		row[1].text = _format(_tuning.get(prop), row[2])


func _save() -> void:
	var err := _tuning.save_json(user_path)
	_status.text = "Saved to %s" % ProjectSettings.globalize_path(user_path) if err == OK else "Save failed (%s)" % error_string(err)


func _reset() -> void:
	_tuning.reset()
	_refresh()
	_status.text = "Reset to defaults"


func _export() -> void:
	var json := _tuning.to_json()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(json.to_utf8_buffer(), EXPORT_NAME, "application/json")
		_status.text = "Downloaded %s" % EXPORT_NAME
		return
	var f := FileAccess.open(export_path(), FileAccess.WRITE)
	if f == null:
		_status.text = "Export failed (%s)" % error_string(FileAccess.get_open_error())
		return
	f.store_string(json)
	_status.text = "Exported to %s" % export_path()


static func _format(v: float, step: float) -> String:
	var decimals := 0 if step >= 1.0 else clampi(int(ceil(-log(step) / log(10.0))), 1, 4)
	return String.num(v, decimals)
