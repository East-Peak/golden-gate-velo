class_name TreeSheetDriver
extends Node
## --trees=<dir> (windowed): a review sheet of the tree models in the game's own light. The real
## forest is hidden; specimens stand on open ground drawn exactly as Forest draws them (MultiMesh,
## tree material, the mid model casting the near model's shadow). Saves one PNG per view, quits:
##   one per kind and size variant: NEAR, MID and FAR side by side, a 1.8 m person marker in front
##   lineup: every variant's near model in a row at riding distance
##   grove_*: a mixed stand near, then the same stand at the near/mid hand-over drawn at each level,
##   then against the sun
##   street_row: a boulevard of street trees of mixed sizes and shapes, from the saddle
## Run with scripts/shots --trees; the wrapper builds the contact sheet.

const SPOT := Vector2(150.0, -560.0)  # open ground near Crissy Field
const SETTLE_FRAMES := 10
const PERSON_M := 1.8
const EYE_M := 1.6

var _ride: Node
var _dir: String
var _root: Node3D
var _side: Vector3  # along the row, the sun from the left-front
var _view_dir: Vector3


func configured(ride: Node, dir: String) -> TreeSheetDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	run.call_deferred()
	return self


func run() -> void:
	_ride.bike.enabled = false
	_ride.bike.visible = false
	_ride.hud.visible = false
	_ride.world.forest_node.visible = false
	var to_sun: Vector3 = _ride.world.look_rig.sun.global_transform.basis.z
	var flat_sun := Vector3(to_sun.x, 0, to_sun.z).normalized()
	_view_dir = -flat_sun.rotated(Vector3.UP, deg_to_rad(110.0))  # sun over the left shoulder
	_side = _view_dir.cross(Vector3.UP).normalized()
	var n := 0
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			await _variant_view(kind, v, n)
			n += 1
	await _lineup(n)
	n += 1
	await _grove(n, 22.0, [TreeLodPlan.Lod.NEAR], "grove_near", false)
	await _grove(n + 1, 150.0, [TreeLodPlan.Lod.NEAR], "grove_150_near", false)
	await _grove(n + 2, 150.0, [TreeLodPlan.Lod.MID], "grove_150_mid", false)
	await _grove(n + 3, 380.0, [TreeLodPlan.Lod.MID], "grove_380_mid", false)
	await _grove(n + 4, 380.0, [TreeLodPlan.Lod.FAR], "grove_380_far", false)
	await _grove(n + 5, 30.0, [TreeLodPlan.Lod.NEAR], "grove_backlit", true)
	await _stretch(n + 6)
	await _street_row(n + 7)
	print("TREES saved to ", _dir)
	get_tree().quit()


func _variant_view(kind: int, v: int, n: int) -> void:
	_clear()
	var size := TreeModels.nominal_size(kind, v)
	var gap := maxf(size.x * 1.25, 4.0)
	for i in 3:
		var p := SPOT + _flat(_side) * (i - 1) * gap
		_plant(kind, v, [TreeLodPlan.Lod.NEAR, TreeLodPlan.Lod.MID, TreeLodPlan.Lod.FAR][i], p, 0.0)
	_person(SPOT - _flat(_side) * gap + _flat(-_view_dir) * size.x * 0.6)
	var fov: float = _ride.camera.fov
	var d := maxf(size.y * 1.15 / (2.0 * tan(deg_to_rad(fov) * 0.5)), gap * 3.4 / (2.0 * tan(deg_to_rad(fov) * 0.5) * 1.6))
	await _shoot(SPOT - _flat(_view_dir) * d, size.y * 0.45, "%02d_%s_v%d" % [n, TreeModels.Kind.keys()[kind].to_lower(), v])


func _lineup(n: int) -> void:
	_clear()
	var x := 0.0
	var specimens: Array = []
	for kind in TreeModels.Kind.values():
		for v in TreeModels.VARIANTS[kind].size():
			var w := TreeModels.nominal_size(kind, v).x
			specimens.append([kind, v, x + w * 0.5])
			x += w * 0.85
	for s in specimens:
		_plant(s[0], s[1], TreeLodPlan.Lod.NEAR, SPOT + _flat(_side) * (s[2] - x * 0.5), 0.0)
	_person(SPOT + _flat(-_view_dir) * 6.0)
	await _shoot(SPOT - _flat(_view_dir) * 75.0, 12.0, "%02d_lineup" % n)


## Placement stretches each model to the measured crown (x/z) and height (y): the ends of the
## range the models must survive, beside the unstretched model.
func _stretch(n: int) -> void:
	_clear()
	var K := TreeModels.Kind
	var row := [[K.CYPRESS, 2, Vector2(1, 1)], [K.CYPRESS, 2, Vector2(0.6, 1)], [K.CYPRESS, 2, Vector2(1.5, 1)],
		[K.PINE, 1, Vector2(1, 0.7)], [K.PINE, 1, Vector2(1, 1.4)], [K.EUCALYPTUS, 1, Vector2(1.4, 0.8)]]
	for i in row.size():
		_plant(row[i][0], row[i][1], TreeLodPlan.Lod.NEAR, SPOT + _flat(_side) * (i - 2.5) * 15.0, 0.0, 1.0, row[i][2])
	await _shoot(SPOT - _flat(_view_dir) * 80.0, 12.0, "%02d_stretch" % n)


## Street trees down both sides of a road at measured-like sizes, each its own shape, as Forest
## places them; seen from the saddle.
func _street_row(n: int) -> void:
	_clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var K := TreeModels.Kind
	for i in 12:
		for side: float in [-1.0, 1.0]:
			var p := SPOT + _flat(_view_dir) * (i * 8.0 + rng.randf_range(-1, 1)) + _flat(_side) * side * 7.0
			var h := rng.randf_range(4.5, 12.0)
			var c := h * rng.randf_range(0.5, 0.8)
			var v := TreeModels.variant_for(K.STREET, h, c)
			var size := TreeModels.nominal_size(K.STREET, v)
			_plant(K.STREET, v, TreeLodPlan.Lod.NEAR, p, rng.randf() * TAU, 1.0, Vector2(c / size.x, h / size.y), TreeModels.shape_for(K.STREET, p))
	await _shoot(SPOT - _flat(_view_dir) * 6.0, 2.0, "%02d_street_row" % n)


## A mixed stand like the Presidio's planted forest: tall cypress, gums in a patch, a few pines,
## young trees at the edge.
func _grove(n: int, dist: float, lods: Array, name: String, backlit: bool) -> void:
	_clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var K := TreeModels.Kind
	for gx in range(-5, 6):
		for gz in range(0, 5):
			var p := SPOT + _flat(_side) * (gx * 7.5 + rng.randf_range(-2, 2)) + _flat(_view_dir) * (gz * 7.5 + rng.randf_range(-2, 2))
			var r := rng.randf()
			var kind: int = K.EUCALYPTUS if gx > 2 else (K.PINE if r < 0.2 else K.CYPRESS)
			var v: int = TreeModels.DEFAULT_VARIANT[kind]
			if gz == 0 and r > 0.6:
				v = 0
			if gz == 0 and r < 0.12:
				kind = K.SHRUB
				v = 0
			for lod in lods:
				_plant(kind, v, lod, p, rng.randf() * TAU, rng.randf_range(0.85, 1.15))
	var dir := _view_dir
	if backlit:
		var to_sun: Vector3 = _ride.world.look_rig.sun.global_transform.basis.z
		dir = Vector3(to_sun.x, 0, to_sun.z).normalized()
	# far views from a rise, as the far crowns are seen over the ground between
	await _shoot(SPOT + _flat(dir) * 15.0 - _flat(dir) * dist, 9.0 if dist < 100.0 else 8.0, "%02d_%s" % [n, name], EYE_M if dist < 300.0 else 40.0)


func _plant(kind: int, v: int, lod: int, p: Vector2, yaw: float, s := 1.0, stretch := Vector2.ONE, shape := 0) -> void:
	var size := TreeModels.nominal_size(kind, v) * s * stretch
	var y: float = _ride.world.height_field.height_at(p.x, p.y) - 0.25
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var far := lod == TreeLodPlan.Lod.FAR
	mm.mesh = TreeModels.far_mesh_for(kind, v) if far else TreeModels.variant_mesh(kind, v, lod, shape)
	mm.instance_count = 1
	var scale := TreeModels.instance_scale(kind, v, size.y, size.x)
	if far:
		scale = TreeModels.far_scale_for(kind, size.y, size.x)
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale.x, scale.y, scale.x))
	mm.set_instance_transform(0, Transform3D(basis, Vector3(p.x, y, p.y)))
	mm.set_instance_color(0, TreeModels.far_color(kind) if far else Color.WHITE)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = Look.tree_material(lod == TreeLodPlan.Lod.NEAR)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(mi)
	if lod == TreeLodPlan.Lod.NEAR:
		var proxy := MultiMeshInstance3D.new()
		proxy.multimesh = mm.duplicate()
		proxy.multimesh.mesh = TreeModels.variant_mesh(kind, v, TreeLodPlan.Lod.MID, shape)
		proxy.material_override = Look.tree_material(false)
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_root.add_child(proxy)


func _person(p: Vector2) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.45, PERSON_M, 0.3)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = Look.material(Color(0.85, 0.15, 0.12))
	mi.position = Vector3(p.x, _ground(p) + PERSON_M * 0.5, p.y)
	_root.add_child(mi)


func _shoot(e: Vector2, look_up_m: float, name: String, eye_m := EYE_M) -> void:
	var eye := Vector3(e.x, _ground(e) + eye_m, e.y)
	var target := Vector3(SPOT.x, _ground(SPOT) + look_up_m, SPOT.y)
	_ride.camera.fixed_view = Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])
	print("TREES view ", name)


func _clear() -> void:
	if _root != null:
		_root.queue_free()
	_root = Node3D.new()
	_ride.world.add_child(_root)


func _ground(p: Vector2) -> float:
	var w: WorldBuilder = _ride.world
	return w.visual_y(maxf(w.height_field.height_at(p.x, p.y), 0.0))


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)
