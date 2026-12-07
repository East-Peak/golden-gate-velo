class_name Look
extends RefCounted
## The one place surface looks are made. Everything in the scene asks for its material here. All
## lit materials share the toon shader family and the global Look uniforms, so the sliders in
## Tuning drive every material at once through apply_tuning().

const SHADER_DIR := "res://game/shaders/"
const EXAG_NONE := 0
const EXAG_INSTANCE := 1
const EXAG_VERTEX := 2
const HERO_RIM := 0.45
const FOLIAGE_TRANSLUCENCY := 0.45
## Trees are dark albedo: their shaded side gets this many times the ground's sky fill.
const TREE_SHADE_FILL := 2.2
## Tree outlines vanish this close to the camera (a chase camera can sit inside a canopy).
const TREE_HULL_NEAR_CUT_M := 12.0
## Trunk outlines are this share of the world's line width.
const TREE_HULL_WIDTH := 0.6

static var _cache := {}


## Pushes the Look sliders into the shader globals every material reads.
static func apply_tuning(t: Tuning) -> void:
	RenderingServer.global_shader_parameter_set("look_band_count", t.band_count)
	RenderingServer.global_shader_parameter_set("look_band_softness", t.band_softness)
	RenderingServer.global_shader_parameter_set("look_exag", t.terrain_exaggeration)
	RenderingServer.global_shader_parameter_set("look_outline_strength", t.outline_strength)
	RenderingServer.global_shader_parameter_set("look_outline_width", t.outline_width)
	RenderingServer.global_shader_parameter_set("look_saturation", t.saturation)
	RenderingServer.global_shader_parameter_set("look_contrast", t.contrast)
	RenderingServer.global_shader_parameter_set("look_fog_density", t.fog_density)


static func shader(name: String) -> Shader:
	return load(SHADER_DIR + name + ".gdshader")


## A flat-colored lit material with a thin outline for the bike and rider, the one thing always on
## screen: a stronger warm rim than the world so he reads against any ground. Closed meshes only.
static func material(color: Color) -> Material:
	var key := "flat" + color.to_html()
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader("toon")
		m.set_shader_parameter("albedo", color)
		m.set_shader_parameter("use_vertex_color", false)
		m.set_shader_parameter("rim_strength", HERO_RIM)
		m.next_pass = hull(false, EXAG_NONE)
		_cache[key] = m
	return _cache[key]


## For meshes that carry their own color per vertex (or per MultiMesh instance). `outlined` adds
## the hull pass, which needs a closed mesh (smooth_normals: normals stored in CUSTOM0).
static func vertex_color_material(exag_mode: int = EXAG_NONE, outlined: bool = false, smooth_normals: bool = false) -> Material:
	var key := "vcol%d%s%s" % [exag_mode, outlined, smooth_normals]
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader("toon")
		m.set_shader_parameter("exag_mode", exag_mode)
		m.set_shader_parameter("color_from_uv", exag_mode == EXAG_INSTANCE)
		if outlined:
			m.next_pass = hull(smooth_normals, exag_mode)
		_cache[key] = m
	return _cache[key]


## A landmark model's cel material: its base color (sRGB) times the mesh's linear vertex color, and, for a generated
## model, its one albedo texture. Never stretched by the exaggeration shader: the node's placement does that.
static func landmark_material(albedo: Color, texture: Texture2D) -> Material:
	var m := ShaderMaterial.new()
	m.shader = shader("toon")
	m.set_shader_parameter("albedo", albedo.srgb_to_linear())  # the Compatibility renderer does not convert a source_color uniform
	m.set_shader_parameter("vertex_color_linear", true)
	m.set_shader_parameter("use_albedo_tex", texture != null)
	if texture != null:
		m.set_shader_parameter("albedo_tex", texture)
	return m


## Instanced trees: color from the mesh UVs tinted per instance, lifted with the exaggeration,
## sun glowing through the shaded side. `outlined` adds the hull (near models only) around the
## trunks and limbs; foliage is left to the post pass's edges.
static func tree_material(outlined: bool) -> Material:
	var key := "tree%s" % outlined
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader("toon")
		m.set_shader_parameter("exag_mode", EXAG_INSTANCE)
		m.set_shader_parameter("color_from_uv", true)
		m.set_shader_parameter("translucency", FOLIAGE_TRANSLUCENCY)
		m.set_shader_parameter("shade_fill", TREE_SHADE_FILL)
		if outlined:
			m.next_pass = hull(true, EXAG_INSTANCE).duplicate()
			m.next_pass.set_shader_parameter("near_cut_m", TREE_HULL_NEAR_CUT_M)
			m.next_pass.set_shader_parameter("skip_foliage", true)
			m.next_pass.set_shader_parameter("width_scale", TREE_HULL_WIDTH)
		_cache[key] = m
	return _cache[key]


static func hull(smooth_normals: bool, exag_mode: int) -> Material:
	var key := "hull%s%d" % [smooth_normals, exag_mode]
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = shader("outline_hull")
		m.set_shader_parameter("use_smooth_normal", smooth_normals)
		m.set_shader_parameter("exag_mode", exag_mode)
		m.render_priority = 100
		_cache[key] = m
	return _cache[key]


static func wall_material() -> Material:
	if not _cache.has("wall"):
		var m := ShaderMaterial.new()
		m.shader = shader("building")
		m.next_pass = hull(true, EXAG_VERTEX)
		_cache["wall"] = m
	return _cache["wall"]


## The soft multiply ellipse under the bike.
static func contact_shadow_material() -> Material:
	if not _cache.has("contact"):
		var m := ShaderMaterial.new()
		m.shader = shader("contact_shadow")
		_cache["contact"] = m
	return _cache["contact"]


static func marking_material() -> Material:
	if not _cache.has("marking"):
		var m := ShaderMaterial.new()
		m.shader = shader("marking")
		_cache["marking"] = m
	return _cache["marking"]


## cover: GroundMask.code_image() as a texture; cover_grid: its first node (x, z) and spacing.
static func terrain_material(cover: Texture2D, cover_grid: Vector3, roads: Texture2D, noise: Texture2D, road_rect: Vector4) -> Material:
	var m := ShaderMaterial.new()
	m.shader = shader("terrain")
	m.set_shader_parameter("cover_codes", cover)
	m.set_shader_parameter("cover_grid", cover_grid)
	m.set_shader_parameter("road_tex", roads)
	m.set_shader_parameter("noise_tex", noise)
	m.set_shader_parameter("road_rect", road_rect)
	m.set_shader_parameter("road_range", RoadMask.RANGE_M)
	return m


static func water_material(height: Texture2D, noise: Texture2D, rect: Vector4) -> Material:
	var m := ShaderMaterial.new()
	m.shader = shader("water")
	m.set_shader_parameter("height_tex", height)
	m.set_shader_parameter("noise_tex", noise)
	m.set_shader_parameter("height_rect", rect)
	return m
