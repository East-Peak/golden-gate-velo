class_name WorldBuilder
extends Node3D
## Builds the world for one data folder: chunked terrain, road ribbons, buildings with colliders,
## a sea plane, sun and sky. Heights stay true everywhere; the picture alone is stretched by
## terrain_exaggeration, in exactly one place: visual_y(). Terrain and roads sit under one node
## whose Y scale is that factor; building nodes are moved, never stretched, so their heights stay
## real. Both follow the slider live without rebuilding any mesh.

const CHUNK_CELLS := 50

var height_field: HeightField
var route: Route
var data_dir: String
var _tuning: Tuning
var _stretched: Node3D  # terrain + roads
var _buildings: Array[Dictionary] = []  # {node, base_y}
var _sun: DirectionalLight3D
var _env: Environment


## Returns false if the data folder is missing or unreadable.
func build(dir: String, tuning: Tuning) -> bool:
	data_dir = dir
	_tuning = tuning
	height_field = HeightField.load_dir(dir)
	route = Route.load_dir(dir)
	if height_field == null or route == null:
		return false
	_stretched = Node3D.new()
	_stretched.name = "Stretched"
	add_child(_stretched)
	_build_terrain()
	_build_roads()
	_build_buildings()
	_build_sea()
	_build_sky_and_sun()
	tuning.changed.connect(apply_tuning)
	apply_tuning()
	return true


## The one place that turns a true height into a displayed height.
func visual_y(true_y: float) -> float:
	return true_y * _tuning.terrain_exaggeration


func apply_tuning() -> void:
	_stretched.scale.y = _tuning.terrain_exaggeration
	for b in _buildings:
		b.node.position.y = visual_y(b.base_y)
	_sun.rotation_degrees = Vector3(-_tuning.sun_elevation_deg, _tuning.sun_azimuth_deg, 0.0)
	_sun.light_energy = _tuning.sun_energy
	_env.ambient_light_energy = _tuning.ambient_energy
	_env.fog_density = _tuning.fog_density


func _build_terrain() -> void:
	var hf := height_field
	var parent := Node3D.new()
	parent.name = "Terrain"
	_stretched.add_child(parent)
	for row0 in range(0, hf.rows - 1, CHUNK_CELLS):
		for col0 in range(0, hf.cols - 1, CHUNK_CELLS):
			var cx := mini(CHUNK_CELLS, hf.cols - 1 - col0)
			var cz := mini(CHUNK_CELLS, hf.rows - 1 - row0)
			var mi := MeshInstance3D.new()
			mi.mesh = TerrainChunk.build_mesh(hf, route, col0, row0, cx, cz, 1)
			mi.material_override = Look.vertex_color_material()
			parent.add_child(mi)


func _build_roads() -> void:
	var meshes := RoadMesh.build(route.roads, height_field)
	for key in meshes:
		var mi := MeshInstance3D.new()
		mi.name = "Road_" + key
		mi.mesh = meshes[key]
		mi.material_override = Look.vertex_color_material()
		_stretched.add_child(mi)


func _build_buildings() -> void:
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join("buildings.json")))
	if not list is Array:
		return
	var parent := Node3D.new()
	parent.name = "Buildings"
	add_child(parent)
	for b in list:
		var built := BuildingMesh.build(b.footprint, float(b.height_m))
		var node := StaticBody3D.new()
		node.name = str(b.id)
		var mi := MeshInstance3D.new()
		mi.mesh = built.mesh
		mi.material_override = Look.vertex_color_material()
		node.add_child(mi)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(built.faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		node.add_child(cs)
		parent.add_child(node)
		_buildings.append({"node": node, "base_y": float(b.base_y)})


func _build_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(20000, 20000)
	var mi := MeshInstance3D.new()
	mi.name = "Sea"
	mi.mesh = plane
	mi.material_override = Look.material(Color(0.20, 0.38, 0.50))
	add_child(mi)


func _build_sky_and_sun() -> void:
	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 150.0
	add_child(_sun)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.50, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.80, 0.88)
	sky_mat.ground_horizon_color = Color(0.72, 0.80, 0.88)
	sky_mat.ground_bottom_color = Color(0.45, 0.50, 0.55)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.72, 0.80, 0.88)
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
