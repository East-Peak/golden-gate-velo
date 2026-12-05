extends Node3D
## Look spike driver. Query/CLI args: cam=near|mid|far outline=none|hull|post|both
## grade=none|env|post fog=0|1 bands=N orbit=0|1 hud=0|1 shot=<abs png path> wait=<frames>
## Desktop: godot --path . -- cam=far outline=hull   Web: index.html?cam=far&outline=hull
## Keys: 1/2/3 camera, O outline, F fog, G grade, B bands, Space orbit.

const TOON := preload("res://shaders/toon.gdshader")
const HULL := preload("res://shaders/outline_hull.gdshader")
const POST := preload("res://shaders/post_outline_grade.gdshader")
const OUTLINE_MODES := ["none", "hull", "post", "both"]
const GRADE_MODES := ["none", "env", "post"]
const CAMS := ["near", "mid", "far"]

@export var outline_mode := "hull"
@export var grade_mode := "post"
@export var fog_on := true
@export var cam_mode := "mid"
@export var band_count := 5
@export_range(0.0, 1.0) var band_softness := 0.3
@export_range(0.0, 1.0) var outline_strength := 0.75
@export_range(0.0, 6.0) var outline_width_px := 1.25
@export_range(0.0, 0.01) var fog_density := 0.0007
@export_range(0.0, 2.0) var saturation := 1.12
@export_range(0.5, 1.8) var contrast := 1.04
@export var orbit := true
@export var show_hud := true

var _args: Dictionary = {}
var _toon_mats: Array[ShaderMaterial] = []
var _outline_plain: ShaderMaterial
var _outline_smooth: ShaderMaterial
var _smooth_mats: Array[ShaderMaterial] = []
var _hull_mats: Array[ShaderMaterial] = []  # closed meshes only: open surfaces can't take a hull
var _env: Environment
var _post: ShaderMaterial
var _post_mi: MeshInstance3D
var _cam: Camera3D
var _label: Label
var _bike_pos := Vector3.ZERO
var _bike_fwd := Vector3.FORWARD
var _angle := 0.6
var _frame := 0
var _times: Array[float] = []
var _stat_clock := 0.0
var _boot_ms := 0


func _ready() -> void:
	_boot_ms = Time.get_ticks_msec()
	_parse_args()
	_apply_args()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_build_materials()
	_build_world(rng)
	_build_camera_and_post()
	_build_hud()
	_apply_modes()
	_place_camera(0.0)


func _parse_args() -> void:
	var raw: Array = []
	if OS.has_feature("web"):
		var qs: String = str(JavaScriptBridge.eval("window.location.search", true)).trim_prefix("?")
		raw = qs.split("&", false)
	else:
		raw = OS.get_cmdline_user_args()
	for item in raw:
		var kv := str(item).trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]


func _apply_args() -> void:
	outline_mode = _args.get("outline", outline_mode)
	grade_mode = _args.get("grade", grade_mode)
	cam_mode = _args.get("cam", cam_mode)
	fog_on = _args.get("fog", "1" if fog_on else "0") == "1"
	band_count = int(_args.get("bands", band_count))
	orbit = _args.get("orbit", "1" if orbit else "0") == "1"
	show_hud = _args.get("hud", "1" if show_hud else "0") == "1"
	band_softness = float(_args.get("soft", band_softness))
	outline_strength = float(_args.get("ostr", outline_strength))
	outline_width_px = float(_args.get("owidth", outline_width_px))
	fog_density = float(_args.get("fogd", fog_density))
	saturation = float(_args.get("sat", saturation))
	contrast = float(_args.get("con", contrast))
	if _args.has("angle"):
		_angle = float(_args["angle"])


func _toon(albedo: Color, hull: bool = true, smooth: bool = false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("albedo", albedo)
	_toon_mats.append(m)
	if hull:
		_hull_mats.append(m)
	if smooth:
		_smooth_mats.append(m)
	return m


func _build_materials() -> void:
	_outline_plain = ShaderMaterial.new()
	_outline_plain.render_priority = 100  # after the post quad (-100), see FINDINGS
	_outline_plain.shader = HULL
	_outline_smooth = ShaderMaterial.new()
	_outline_smooth.render_priority = 100
	_outline_smooth.shader = HULL
	_outline_smooth.set_shader_parameter("use_smooth_normal", true)


func _build_world(rng: RandomNumberGenerator) -> void:
	var white := Color.WHITE
	_add_mesh(LookWorld.terrain_mesh(), _toon(white, false), false)
	_add_mesh(LookWorld.road_meshes(), _toon(white, false), false)
	_add_mesh(LookWorld.sea_mesh(), _toon(white, false), false)
	var town := LookWorld.road_point(0.5) + Vector3(0, 0, 45)
	_add_mesh(LookWorld.buildings_mesh(rng, town), _toon(white, true, true), true)
	for t in LookWorld.trees(rng, 300, _toon(Color(0.36, 0.26, 0.20)), _toon(white)):
		add_child(t)
	var bike := LookWorld.bike(_toon(Color(0.80, 0.16, 0.14)), _toon(Color(0.15, 0.30, 0.45)),
		_toon(Color(0.80, 0.60, 0.48)), _toon(Color(0.16, 0.16, 0.2)))
	var p0 := LookWorld.road_point(0.5)
	var p1 := LookWorld.road_point(0.501)
	_bike_pos = p0 + Vector3(0, 0.3, 0)
	_bike_fwd = (p1 - p0).normalized()
	bike.transform = Transform3D(Basis.looking_at(_bike_fwd, Vector3.UP), _bike_pos)
	add_child(bike)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -125.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.light_energy = 0.7
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 300.0
	sun.shadow_bias = float(_args.get("bias", 0.1))
	sun.shadow_normal_bias = float(_args.get("nbias", 1.5))
	sun.shadow_enabled = _args.get("shadow", "1") == "1"
	add_child(sun)
	var we := WorldEnvironment.new()
	_env = load("res://look_environment.tres") if ResourceLoader.exists("res://look_environment.tres") else LookEnv.make()
	we.environment = _env
	add_child(we)


func _add_mesh(mesh: Mesh, mat: Material, _smooth: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	return mi


func _build_camera_and_post() -> void:
	_cam = Camera3D.new()
	_cam.near = 0.5
	_cam.far = 3500.0
	_cam.fov = 60.0
	add_child(_cam)
	_post = ShaderMaterial.new()
	_post.shader = POST
	_post.render_priority = -100
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	_post_mi = MeshInstance3D.new()
	_post_mi.mesh = quad
	_post_mi.material_override = _post
	_post_mi.extra_cull_margin = 16384.0
	_post_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cam.add_child(_post_mi)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	_label = Label.new()
	_label.position = Vector2(12, 8)
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	layer.add_child(_label)
	layer.visible = show_hud
	add_child(layer)


func _apply_modes() -> void:
	var hull := outline_mode == "hull" or outline_mode == "both"
	for m in _toon_mats:
		m.set_shader_parameter("band_count", band_count)
		m.set_shader_parameter("band_softness", band_softness)
		m.next_pass = ((_outline_smooth if m in _smooth_mats else _outline_plain) if hull else null) if m in _hull_mats else null
	var post_edges := outline_mode == "post" or outline_mode == "both"
	var post_grade := grade_mode == "post"
	_post_mi.visible = post_edges or post_grade
	_post.set_shader_parameter("edges_on", post_edges)
	_post.set_shader_parameter("grade_on", post_grade)
	for o in [_outline_plain, _outline_smooth]:
		o.set_shader_parameter("outline_strength", outline_strength)
		o.set_shader_parameter("width_px", outline_width_px)
	_post.set_shader_parameter("edge_strength", outline_strength)
	_post.set_shader_parameter("saturation", saturation)
	_post.set_shader_parameter("contrast", contrast)
	_env.fog_density = fog_density
	_env.adjustment_saturation = saturation
	_env.adjustment_contrast = contrast
	_env.fog_enabled = fog_on
	_env.adjustment_enabled = grade_mode == "env"


func _place_camera(delta: float) -> void:
	if orbit:
		_angle += delta * 0.15
	var focus := _bike_pos + Vector3(0, 0.9, 0)
	var dist := 3.6
	var elev := 0.10
	match cam_mode:
		"mid":
			focus = LookWorld.road_point(0.5) + Vector3(-10, 15, 20)
			dist = 120.0
			elev = 0.32
		"far":
			focus = LookWorld.road_point(0.45) + Vector3(0, 20, 0)
			dist = 700.0
			elev = 0.2
	var off := Vector3(cos(_angle), elev * 2.0, sin(_angle)).normalized() * dist
	_cam.global_position = focus + off
	_cam.look_at(focus)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	match event.keycode:
		KEY_1: cam_mode = "near"
		KEY_2: cam_mode = "mid"
		KEY_3: cam_mode = "far"
		KEY_O: outline_mode = OUTLINE_MODES[(OUTLINE_MODES.find(outline_mode) + 1) % OUTLINE_MODES.size()]
		KEY_G: grade_mode = GRADE_MODES[(GRADE_MODES.find(grade_mode) + 1) % GRADE_MODES.size()]
		KEY_F: fog_on = not fog_on
		KEY_B: band_count = [0, 2, 3, 4, 5, 6][([0, 2, 3, 4, 5, 6].find(band_count) + 1) % 6]
		KEY_SPACE: orbit = not orbit
	_apply_modes()


func _process(delta: float) -> void:
	_frame += 1
	_place_camera(delta)
	_times.append(delta)
	if _times.size() > 120:
		_times.pop_front()
	var avg := 0.0
	for t in _times:
		avg += t
	avg /= maxf(_times.size(), 1)
	var fps := 1.0 / maxf(avg, 0.0001)
	_label.text = "%.0f FPS (%.1f ms)  cam=%s outline=%s grade=%s fog=%s bands=%d\n[1/2/3 cam  O outline  G grade  F fog  B bands  Space orbit]" % [
		fps, avg * 1000.0, cam_mode, outline_mode, grade_mode, str(fog_on), band_count]
	_stat_clock += delta
	if _stat_clock > 3.0:
		_stat_clock = 0.0
		print("[look] fps=%.1f ms=%.2f cam=%s outline=%s grade=%s fog=%s" % [fps, avg * 1000.0, cam_mode, outline_mode, grade_mode, str(fog_on)])
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.lookStats={fps:%.1f,ms:%.2f,ttff:%d}" % [fps, avg * 1000.0, _boot_ms], true)
	if _args.has("shot") and _frame == int(_args.get("wait", 25)):
		var img := get_viewport().get_texture().get_image()
		img.save_png(_args["shot"])
		print("[look] saved ", _args["shot"])
		get_tree().quit()
