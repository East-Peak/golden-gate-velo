class_name LookEnv
extends RefCounted
## Builds the shared Environment: stylized sky, low ambient (toon shader supplies shadow tint),
## depth + height fog tinted toward the horizon, and BCS adjustments. Saved as look_environment.tres.

const SKY_SHADER := "res://shaders/sky_stylized.gdshader"


static func make() -> Environment:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load(SKY_SHADER)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.85)
	env.ambient_light_energy = 0.28
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.78, 0.88, 0.95)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0007
	env.fog_sky_affect = 0.0
	env.fog_height = 18.0
	env.fog_height_density = 0.004
	env.adjustment_enabled = false
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.2
	return env
