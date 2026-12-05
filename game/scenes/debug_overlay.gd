class_name DebugOverlay
extends CanvasLayer
## F3 toggles a small readout: fps (averaged over half a second), frame time, draw calls,
## primitives, and the bike's position and speed.

const WINDOW_S := 0.5

var _label: Label
var _bike: BikeController
var _frames := 0
var _elapsed := 0.0
var _fps := 0.0


func configured(bike: BikeController) -> DebugOverlay:
	_bike = bike
	return self


func _init() -> void:
	layer = 30
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", Color(1, 1, 0.6))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_label.position = Vector2(14, 56)
	add_child(_label)
	visible = false


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		visible = not visible


func _process(dt: float) -> void:
	_frames += 1
	_elapsed += dt
	if _elapsed >= WINDOW_S:
		_fps = _frames / _elapsed
		_frames = 0
		_elapsed = 0.0
	if not visible:
		return
	var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var text := "%.0f fps  %.1f ms\n%d draw calls\n%.2f M primitives" % [_fps, 1000.0 / maxf(_fps, 1.0), calls, prims / 1.0e6]
	if _bike != null:
		text += "\nx %.0f  z %.0f  y %.1f\n%.1f km/h" % [_bike.state.x, _bike.state.z, _bike.global_position.y, _bike.state.speed * 3.6]
	_label.text = text
