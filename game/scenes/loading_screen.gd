class_name LoadingScreen
extends CanvasLayer
## A plain full-window card with a progress line, shown while the world builds across frames, with
## the OpenStreetMap credit along the bottom.

var _label: Label
var _bar: ColorRect


func _init() -> void:
	layer = 20
	var back := ColorRect.new()
	back.color = Color(0.07, 0.09, 0.12)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 26)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_label)
	_bar = ColorRect.new()
	_bar.color = Color(0.82, 0.14, 0.16)
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bar.position = Vector2(0, 0)
	back.add_child(_bar)
	_label.text = "Presidio"
	var credit := Label.new()
	credit.text = Credits.OSM_LINE + "    (C in the game for all credits)"
	credit.add_theme_font_size_override("font_size", 16)
	credit.modulate.a = 0.8
	credit.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 28)
	credit.grow_horizontal = Control.GROW_DIRECTION_BOTH
	credit.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(credit)


func update(text: String, fraction: float) -> void:
	_label.text = text
	var width := get_viewport().get_visible_rect().size
	_bar.position = Vector2(0, width.y - 8)
	_bar.size = Vector2(width.x * fraction, 8)
