class_name LookRig
extends Node
## The scene-wide look: stylized sky, marine haze (exponential + height fog tinted to the horizon),
## the warm low sun with soft shadows, the cool sky fill, and the full-screen outline + grade pass
## that rides on the camera. Sliders from Tuning are applied live.

const HORIZON := Color(0.79, 0.85, 0.90)
const SUN_COLOR := Color(1.0, 0.86, 0.68)
## Sky fill hue: neutral overcast gray at shadow_coolness 0, clear-sky blue-violet at 1.
const FILL_NEUTRAL := Color(0.86, 0.86, 0.86)
const FILL_COOL := Color(0.62, 0.72, 1.0)
const SHADOW_DISTANCE_M := 220.0
const POST_SHADER := "post_outline_grade"

var sun: DirectionalLight3D
var env: Environment
var _post: MeshInstance3D
var _tuning: Tuning
var _camera: Camera3D


func setup(parent: Node, tuning: Tuning) -> void:
	_tuning = tuning
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = SUN_COLOR
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = SHADOW_DISTANCE_M
	sun.directional_shadow_split_1 = 0.18
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.5
	sun.light_angular_distance = 0.0
	parent.add_child(sun)
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = Look.shader("sky_stylized")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.0  # the sky fill is added per surface (look_sky_fill)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR  # the post pass is the display transform
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = HORIZON
	env.fog_sun_scatter = 0.18
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	RenderingServer.global_shader_parameter_set("look_fog_color", Vector3(HORIZON.r, HORIZON.g, HORIZON.b))
	apply_tuning(tuning)
	tuning.changed.connect(apply_tuning.bind(tuning))


func apply_tuning(t: Tuning) -> void:
	sun.rotation_degrees = Vector3(-t.sun_elevation_deg, t.sun_azimuth_deg, 0.0)
	sun.light_energy = t.sun_energy
	var fill := FILL_NEUTRAL.lerp(FILL_COOL, t.shadow_coolness) * t.sky_fill_energy
	RenderingServer.global_shader_parameter_set("look_sky_fill", Vector3(fill.r, fill.g, fill.b))
	RenderingServer.global_shader_parameter_set("look_exposure", t.exposure)
	env.fog_height = t.fog_height_m
	_apply_haze()
	var to_sun := sun.transform.basis.z
	RenderingServer.global_shader_parameter_set("look_sun_dir", to_sun)
	Look.apply_tuning(t)


func attach_post(camera: Camera3D) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var m := ShaderMaterial.new()
	m.shader = Look.shader(POST_SHADER)
	m.render_priority = -100
	_post = MeshInstance3D.new()
	_post.name = "PostOutlineGrade"
	_post.mesh = quad
	_post.material_override = m
	_post.extra_cull_margin = 16384.0
	_post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(_post)
	_camera = camera


func _process(_dt: float) -> void:
	if _camera != null:
		_apply_haze()


## Both hazes thin as the camera climbs out of the low ground: the height layer entirely, the
## distance haze down to Tuning.fog_aerial_share.
func _apply_haze() -> void:
	var scale := _haze_scale()
	env.fog_density = _tuning.fog_density * lerpf(_tuning.fog_aerial_share, 1.0, scale)
	env.fog_height_density = _tuning.fog_height_density * scale


func _haze_scale() -> float:
	if _camera == null:
		return 1.0
	var world := get_parent() as WorldBuilder
	var p := _camera.global_position
	var ground := world.visual_y(world.height_field.height_at(p.x, p.z))
	return HazeAltitude.height_scale(p.y - ground, _tuning.fog_height_fade_m)
