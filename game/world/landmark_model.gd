class_name LandmarkModel
extends RefCounted
## Loads a landmark GLB and dresses it in the game's look: every material becomes the cel material with the
## source's base color (times the mesh's vertex color) and, for a generated model, its one albedo texture.


## The model's root node, or null if the file does not load.
static func load_node(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var root := scene.instantiate() as Node3D
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			var color := src.albedo_color if src != null else Color.WHITE
			var tex: Texture2D = src.albedo_texture if src != null else null
			mi.set_surface_override_material(i, Look.landmark_material(color, tex))
	return root
