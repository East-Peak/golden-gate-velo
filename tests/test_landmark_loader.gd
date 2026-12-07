extends GutTest
## The loader's look: every material becomes the game's cel material; base color times vertex color survives, and
## a generated GLB keeps its one albedo texture.

const FIX := "res://tests/fixtures/landmarks/"


func _mesh(root: Node, name: String) -> MeshInstance3D:
	return root.find_child(name, true, false)


## The color the cel shader shows at vertex 0: albedo (linear) times the vertex color as the shader reads it.
func _shown(mi: MeshInstance3D) -> Color:
	var mat := mi.get_surface_override_material(0) as ShaderMaterial
	var albedo := (mat.get_shader_parameter("albedo") as Color).srgb_to_linear()
	var cols: Variant = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var v := Color.WHITE
	if cols != null:
		v = (cols as PackedColorArray)[0]
		if not mat.get_shader_parameter("vertex_color_linear"):
			v = v.srgb_to_linear()
	return Color(albedo.r * v.r, albedo.g * v.g, albedo.b * v.b)


func _close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


func test_every_material_is_the_cel_material() -> void:
	var root := LandmarkModel.load_node(FIX + "multicolor.glb")
	add_child_autofree(root)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var mat := mi.get_surface_override_material(0) as ShaderMaterial
		assert_not_null(mat, mi.name)
		assert_eq(mat.shader, Look.shader("toon"), mi.name)


func test_a_base_color_alone_is_kept() -> void:
	var root := LandmarkModel.load_node(FIX + "multicolor.glb")
	add_child_autofree(root)
	assert_true(_close(_shown(_mesh(root, "plain_red")), Color(0.9, 0.1, 0.1).srgb_to_linear()))


func test_a_vertex_color_over_white_is_kept() -> void:
	var root := LandmarkModel.load_node(FIX + "multicolor.glb")
	add_child_autofree(root)
	assert_true(_close(_shown(_mesh(root, "vertex_green")), Color(0.1, 0.8, 0.1).srgb_to_linear()))


func test_base_color_times_vertex_color_is_kept() -> void:
	var root := LandmarkModel.load_node(FIX + "multicolor.glb")
	add_child_autofree(root)
	var want := Color(0.5, 0.5, 1.0).srgb_to_linear() * Color(1.0, 0.5, 0.5).srgb_to_linear()
	assert_true(_close(_shown(_mesh(root, "product")), Color(want.r, want.g, want.b)))


func test_a_textured_model_keeps_its_albedo_texture() -> void:
	var root := LandmarkModel.load_node(FIX + "textured.glb")
	add_child_autofree(root)
	var mat := _mesh(root, "textured").get_surface_override_material(0) as ShaderMaterial
	assert_true(mat.get_shader_parameter("use_albedo_tex"))
	var tex := mat.get_shader_parameter("albedo_tex") as Texture2D
	assert_not_null(tex)
	assert_eq(tex.get_width(), 4)


func test_an_untextured_model_uses_no_texture() -> void:
	var root := LandmarkModel.load_node(FIX + "multicolor.glb")
	add_child_autofree(root)
	var mat := _mesh(root, "plain_red").get_surface_override_material(0) as ShaderMaterial
	assert_false(mat.get_shader_parameter("use_albedo_tex"))


func test_a_missing_file_is_null() -> void:
	assert_null(LandmarkModel.load_node(FIX + "nope.glb"))
