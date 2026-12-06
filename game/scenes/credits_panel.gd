class_name CreditsPanel
extends CanvasLayer
## C opens the credits over a dim background; C or Esc closes them. The text is Credits.panel_text():
## every map, data and art credit, then Godot Engine's license and its third-party notices. The
## wheel, the arrow keys and Page Up / Page Down scroll it.

signal toggled(open: bool)

const SCROLL_STEP := 60
const MARGIN := 64

var _scroll: ScrollContainer
var _label: Label


func _init() -> void:
	layer = 6
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.06, 0.86)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, MARGIN)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dim.add_child(_scroll)
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.add_theme_font_size_override("font_size", 17)
	_label.add_theme_color_override("font_color", Color(0.94, 0.94, 0.92))
	_scroll.add_child(_label)


func toggle() -> void:
	if _label.text.is_empty():
		_label.text = "CREDITS        C or Esc to close\n\n" + Credits.panel_text()
	visible = not visible
	_scroll.scroll_vertical = 0
	toggled.emit(visible)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("credits") or (visible and event.is_action_pressed("ui_cancel")):
		toggle()
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventKey and event.pressed:
		var step := {KEY_UP: -SCROLL_STEP, KEY_DOWN: SCROLL_STEP, KEY_PAGEUP: -SCROLL_STEP * 8, KEY_PAGEDOWN: SCROLL_STEP * 8}
		if step.has(event.keycode):
			_scroll.scroll_vertical += step[event.keycode]
