class_name LookRig
extends Node
## The scene-wide look: stylized sky, marine haze (exponential + height fog tinted to the horizon),
## the warm low sun with soft shadows, and the full-screen outline + grade pass that rides on the
## camera. Sliders from Tuning are applied live.

const HORIZON := Color(0.80, 0.86, 0.90)
const SUN_COLOR := Color(1.0, 0.80, 0.58)
const AMBIENT := Color(0.82, 0.88, 1.0)
const FILL_SCALE := 1.5  # sky fill as a share of the ambient color and energy
const POST_SHADER := "post_outline_grade"

var sun: DirectionalLight3D
var env: Environment
var _post: MeshInstance3D


func setup(parent: Node, tuning: Tuning) -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = SUN_COLOR
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 380.0
	sun.directional_shadow_split_1 = 0.22
	sun.shadow_bias = 0.08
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
	env.ambient_light_color = AMBIENT
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = HORIZON
	env.fog_sun_scatter = 0.25
	env.fog_sky_affect = 0.0
	env.fog_height_density = 0.004
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	RenderingServer.global_shader_parameter_set("look_fog_color", Vector3(HORIZON.r, HORIZON.g, HORIZON.b))
	apply_tuning(tuning)
	tuning.changed.connect(apply_tuning.bind(tuning))


func apply_tuning(t: Tuning) -> void:
	sun.rotation_degrees = Vector3(-t.sun_elevation_deg, t.sun_azimuth_deg, 0.0)
	sun.light_energy = t.sun_energy
	env.ambient_light_energy = 0.0  # the fill is added per surface (look_fill), not by the engine
	env.fog_density = t.fog_density
	env.fog_height = t.fog_height_m
	Look.apply_tuning(t)


## Direction toward the sun, for shaders that sparkle toward it.
func sun_direction() -> Vector3:
	return sun.global_transform.basis.z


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
