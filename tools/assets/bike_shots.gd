extends SceneTree
## Dev check for game/bike/assets/road_bike.glb: loads it, prints the node tree and key positions, and
## saves windowed review screenshots (side, three-quarter front and rear, top, cockpit and hood close-ups, the
## drivetrain, and a posed view with the bars turned and the cranks rotated, which proves the pivots).
## Run (windowed; a headless run has no renderer):
##   godot --path . --resolution 1200x800 --always-on-top -s tools/assets/bike_shots.gd -- OUT_DIR [lod1]

const VIEWS := {
	"side": [Vector3(2.9, 0.5, 0.0), Vector3(0, 0.5, 0), 0.0],
	"front34": [Vector3(1.7, 1.1, -2.0), Vector3(0, 0.5, 0), 0.0],
	"rear34": [Vector3(-1.7, 1.1, 2.0), Vector3(0, 0.5, 0), 0.0],
	"top": [Vector3(0, 3.0, 0.001), Vector3(0, 0.5, 0), 0.0],
	"cockpit_side": [Vector3(1.1, 0.88, -0.5), Vector3(0, 0.85, -0.5), 0.0],
	"cockpit_34": [Vector3(0.75, 1.15, -1.05), Vector3(0, 0.85, -0.5), 0.0],
	"cockpit_eye": [Vector3(0, 1.45, 0.4), Vector3(0, 0.85, -0.6), 0.0],
	"cockpit_front": [Vector3(0, 0.95, -1.7), Vector3(0, 0.85, -0.5), 0.0],
	"cockpit_rear34_low": [Vector3(0.55, 0.62, 0.05), Vector3(0.05, 0.85, -0.55), 0.0],
	"hood_side": [Vector3(0.62, 0.87, -0.5), Vector3(0.2, 0.86, -0.5), 0.0],
	"hood_34": [Vector3(0.55, 1.0, -0.95), Vector3(0.2, 0.84, -0.6), 0.0],
	"drivetrain_side": [Vector3(1.3, 0.35, 0.05), Vector3(0, 0.3, 0.05), 0.0],
	"chainring_close": [Vector3(0.55, 0.42, -0.05), Vector3(0.03, 0.33, 0.1), 0.0],
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "bike_shots"
	var file := "road_bike_lod1.glb" if args.has("lod1") else "road_bike.glb"
	DirAccess.make_dir_recursive_absolute(out)
	var bike: Node3D = (load("res://game/bike/assets/" + file) as PackedScene).instantiate()
	root.add_child(bike)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.82, 0.84, 0.86)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.72)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	root.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3, 3)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.6, 0.62, 0.6)
	floor_mesh.material_override = floor_mat
	root.add_child(floor_mesh)
	var cam := Camera3D.new()
	cam.fov = 35
	root.add_child(cam)
	cam.current = true
	for i in 4:
		await process_frame
	_print_tree(bike, 0)
	for name in VIEWS:
		await _shoot(cam, VIEWS[name], out + "/%s_%s.png" % [file.get_basename(), name])
	var steer: Node3D = bike.get_node("steer")
	steer.rotate_object_local(Vector3.UP, deg_to_rad(25))
	var crank: Node3D = bike.get_node("crank")
	crank.rotate_x(deg_to_rad(-50))
	for pedal in ["crank/pedal_l", "crank/pedal_r"]:
		bike.get_node(pedal).global_basis = Basis.IDENTITY  # stays level
	bike.get_node("steer/wheel_front").rotate_x(deg_to_rad(40))
	bike.get_node("wheel_rear").rotate_x(deg_to_rad(40))
	await _shoot(cam, VIEWS["front34"], out + "/%s_posed.png" % file.get_basename())
	quit()


func _shoot(cam: Camera3D, view: Array, path: String) -> void:
	cam.position = view[0]
	cam.look_at(view[1], Vector3.UP)
	for i in 3:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)


func _print_tree(node: Node, depth: int) -> void:
	var extra := ""
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var tris := 0
		for s in mi.mesh.get_surface_count():
			tris += mi.mesh.surface_get_array_len(s) if mi.mesh.surface_get_array_index_len(s) == 0 else mi.mesh.surface_get_array_index_len(s)
		extra = "  tris=%d aabb_size=%s" % [tris / 3, mi.get_aabb().size.snappedf(0.001)]
	if node is Node3D:
		print("NODE ", "  ".repeat(depth), node.name, "  local=", (node as Node3D).position.snappedf(0.0001), "  global=", (node as Node3D).global_position.snappedf(0.0001), extra)
	for c in node.get_children():
		_print_tree(c, depth + 1)
