extends GutTest
## Landmark hides, applied before meshing at tile load: a hidden building leaves the batch but keeps its collider,
## a hidden bridge way loses its drawn slab but stays a road. Real tile (5, 2) of data/tiletest.

const DIR := "res://data/tiletest"
const T := Vector2i(5, 2)

static var _grid: TileGrid


func _hides(buildings: Array, ways: Array) -> LandmarkHides:
	var spec := LandmarkSpec.from_dict({"id": "x", "name": "x", "anchor": {"x": 0, "z": 0}, "base": "terrain", "base_y": 0, "points": {}, "ways": {}, "hides": {"buildings": buildings, "ways": ways}})
	return LandmarkHides.for_shown([spec], {"x": "modeled"})


func _read(hides: LandmarkHides = null) -> Dictionary:
	if _grid == null:
		_grid = TileGrid.from_meta(JSON.parse_string(FileAccess.get_file_as_string(DIR + "/meta.json")).tiles)
	return TileLoader.read(DIR, _grid, T, 5.0, 3.0, Vector2.ZERO, hides)


func _verts(d: Dictionary) -> int:
	var n := 0
	for g in d.building_groups:
		n += (g.geo as BuildingGeometry).walls.verts.size() + (g.geo as BuildingGeometry).roofs.verts.size()
	return n


func _a_building_with_a_collider(d: Dictionary) -> String:
	return str(d.colliders[0].id)


func test_a_hidden_building_leaves_the_batch_but_keeps_its_collider() -> void:
	var base := _read()
	var id := _a_building_with_a_collider(base)
	var d := _read(_hides([id], []))
	assert_lt(_verts(d), _verts(base))
	assert_eq(d.colliders.size(), base.colliders.size())
	assert_eq(d.building_count, base.building_count)


func test_a_hidden_bridge_way_loses_its_slab_and_keeps_its_road() -> void:
	var base := _read()
	var bridges: Array = base.roads.filter(func(r: Dictionary) -> bool: return Route.level_of(r) == "bridge")
	var d := _read(_hides([], bridges.map(func(r: Dictionary) -> String: return str(r.id).get_slice(".", 0))))
	assert_lt(d.structures.size(), base.structures.size())
	assert_gt(d.structures.size(), 0, "the tunnels are not bridge ways")
	assert_eq(d.roads.size(), base.roads.size())


func test_no_hides_changes_nothing() -> void:
	var base := _read()
	var d := _read(_hides(["nothing"], ["nothing"]))
	assert_eq(_verts(d), _verts(base))
	assert_eq(d.structures.size(), base.structures.size())
