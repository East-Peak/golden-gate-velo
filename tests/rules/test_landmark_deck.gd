extends GutTest
## The bridge model's `roadway` mesh against the road: after placement at any exaggeration, the deck's top
## surface lies on the road's displayed height. The stand-in model has a flat deck 68 m above the water.

const STANDIN := "res://tests/fixtures/landmarks/standin_bridge.glb"
const BRIDGE_GLB := "res://game/landmarks/golden_gate_bridge/modeled.glb"
const CASES := "res://data/sfcases"
const SPEC := {"id": "golden_gate_bridge", "name": "B", "anchor": {"x": -1046.0, "z": -1611.0}, "base": "datum", "base_y": 0, "points": {}, "ways": {}, "hides": {}}


func _placed(path: String, e: float) -> Node3D:
	var root: Node3D = (load(path) as PackedScene).instantiate()
	root.transform = LandmarkPlacement.transform_for(LandmarkSpec.from_dict(SPEC), e)
	add_child_autofree(root)
	return root


func _road_along_the_standin() -> Array:
	var pts := []
	for k in range(-340, 40, 10):
		pts.append(Vector3(-1046.0, 68.0, -1611.0 + k))
	return pts


func test_the_standin_deck_lies_on_the_road_at_each_exaggeration() -> void:
	for e in [1.0, 1.2, 1.5]:
		var r := LandmarkDeck.compare(_placed(STANDIN, e), _road_along_the_standin(), e)
		assert_gt(r.sampled, 30, "road points over the deck at %s" % e)
		assert_lt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M, "deck against road at %s" % e)


func test_a_deck_off_the_road_is_caught() -> void:
	var high := _road_along_the_standin().map(func(p: Vector3) -> Vector3: return p + Vector3(0, 1.0, 0))
	var r := LandmarkDeck.compare(_placed(STANDIN, 1.2), high, 1.2)
	assert_gt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M)


## Each hidden way is checked against the one mesh that carries it: the carriageways against `roadway`, a sidewalk
## way against its own side's sidewalk mesh. A hidden way with no entry here fails the test: say which mesh draws it.
const MESH_OF_WAY := {
	"537838948": "roadway", "595194543": "roadway",
	"368049578": "sidewalk_west", "1267474226": "sidewalk_east", "970229713": "sidewalk_east",
}


func _spec() -> LandmarkSpec:
	return LandmarkSpec.load_all("res://data/landmarks/landmarks.json")[0]


## {way id (with any .k suffix): points} of every hidden way in the cases tiles, each road once.
func _hidden_ways() -> Dictionary:
	var spec := _spec()
	var ways := {}
	for f in DirAccess.get_directories_at(CASES.path_join("tiles")):
		var roads: Variant = JSON.parse_string(FileAccess.get_file_as_string(CASES.path_join("tiles").path_join(f).path_join("roads.json")))
		for r: Dictionary in roads:
			if spec.hides_way(str(r.id)) and not ways.has(str(r.id)):
				var pts := []
				for p in r.points:
					pts.append(Vector3(p[0], p[1], p[2]))
				ways[str(r.id)] = pts
	return ways


func _placed_bridge(e: float) -> Node3D:
	var root: Node3D = (load(BRIDGE_GLB) as PackedScene).instantiate()
	root.transform = LandmarkPlacement.transform_for(_spec(), e)
	add_child_autofree(root)
	return root


## {covered, total, max_error}: the top of the named mesh under each point against the point's drawn height (y * e).
func _against_mesh(root: Node3D, mesh_name: String, points: Array, e: float) -> Dictionary:
	var mi: MeshInstance3D = root.find_child(mesh_name, true, false)
	var out := {"covered": 0, "total": points.size(), "max_error": 0.0}
	if mi == null:
		return out
	var tris := []
	var faces := mi.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var a: Vector3 = mi.global_transform * faces[i]
		var b: Vector3 = mi.global_transform * faces[i + 1]
		var c: Vector3 = mi.global_transform * faces[i + 2]
		tris.append([a, b, c, minf(a.x, minf(b.x, c.x)), maxf(a.x, maxf(b.x, c.x)), minf(a.z, minf(b.z, c.z)), maxf(a.z, maxf(b.z, c.z))])
	for p: Vector3 in points:
		var top := -INF
		for t: Array in tris:
			if p.x < t[3] or p.x > t[4] or p.z < t[5] or p.z > t[6]:
				continue
			var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(p.x, 1.0e4, p.z), Vector3.DOWN, t[0], t[1], t[2])
			if hit != null:
				top = maxf(top, (hit as Vector3).y)
		if top > -INF:
			out.covered += 1
			out.max_error = maxf(out.max_error, absf(top - p.y * e))
	return out


func test_the_committed_bridge_model_exists_and_loads() -> void:
	assert_true(ResourceLoader.exists(BRIDGE_GLB), "the committed bridge model is missing: %s" % BRIDGE_GLB)
	var scene: Variant = load(BRIDGE_GLB)
	assert_not_null(scene, "the bridge model does not load")
	if scene != null:
		var root := (scene as PackedScene).instantiate()
		add_child_autofree(root)
		for name: String in ["roadway", "sidewalk_east", "sidewalk_west"]:
			assert_not_null(root.find_child(name, true, false), "the model has no mesh named %s" % name)


func test_every_hidden_way_is_in_the_cases_data_and_has_a_mesh() -> void:
	var ways := _hidden_ways()
	var bases := {}
	for id: String in ways:
		bases[id.get_slice(".", 0)] = true
		assert_true(MESH_OF_WAY.has(id.get_slice(".", 0)), "hidden way %s has no mesh assigned in this test" % id)
	for id: String in _spec().hidden_for("modeled").ways:
		assert_true(bases.has(id), "hidden way %s is not in the cases data" % id)


func test_every_hidden_way_lies_on_its_own_mesh_at_each_exaggeration() -> void:
	if not ResourceLoader.exists(BRIDGE_GLB):
		fail_test("the committed bridge model is missing: %s" % BRIDGE_GLB)
		return
	var ways := _hidden_ways()
	for e in [1.0, 1.2, 1.5]:
		var root := _placed_bridge(e)
		for id: String in ways:
			var r := _against_mesh(root, MESH_OF_WAY.get(id.get_slice(".", 0), "roadway"), ways[id], e)
			gut.p("way %s at %s: largest height difference %.3f m, %d of %d points over the mesh" % [id, e, r.max_error, r.covered, r.total])
			assert_lt(r.max_error, Tuning.LANDMARK_DECK_TOLERANCE_M, "way %s against its mesh at %s" % [id, e])


func test_every_point_of_every_hidden_way_has_model_surface_under_it() -> void:
	if not ResourceLoader.exists(BRIDGE_GLB):
		fail_test("the committed bridge model is missing: %s" % BRIDGE_GLB)
		return
	var ways := _hidden_ways()
	assert_gt(ways.size(), 0, "no hidden way found in the cases data")
	var root := _placed_bridge(1.0)
	for id: String in ways:
		var r := _against_mesh(root, MESH_OF_WAY.get(id.get_slice(".", 0), "roadway"), ways[id], 1.0)
		assert_eq(r.covered, r.total, "way %s: points with the model under them" % id)
