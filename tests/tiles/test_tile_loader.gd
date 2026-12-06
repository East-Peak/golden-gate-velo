extends GutTest
## Reading real tiles of the fixture (data/tiletest) the way a worker thread does.

const DIR := "res://data/tiletest"

static var _grid: TileGrid
static var _cache := {}


func _tile(t: Vector2i) -> Dictionary:
	if _grid == null:
		_grid = TileGrid.from_meta(JSON.parse_string(FileAccess.get_file_as_string(DIR + "/meta.json")).tiles)
	if not _cache.has(t):
		_cache[t] = TileLoader.read(DIR, _grid, t, 5.0, 3.0)
	return _cache[t]


func test_a_tile_reads_its_ground_roads_buildings_and_trees() -> void:
	var d := _tile(Vector2i(5, 2))
	assert_true(d.ok)
	assert_eq((d.heights as PackedFloat32Array).size(), 257 * 257)
	assert_eq((d.cover as PackedByteArray).size(), 513 * 513)
	assert_gt(d.roads.size(), 10)
	assert_eq(d.chunks.size(), (256 / TileLoader.CHUNK_CELLS) ** 2)
	assert_gt(d.building_groups.size(), 0)
	assert_gt(d.trees.size(), 0)
	assert_eq((d.road_image as Image).get_width(), 513)


func test_a_missing_tile_is_not_ok() -> void:
	assert_false(_tile(Vector2i(0, 0)).ok)


func test_bridges_and_tunnels_get_plain_structures() -> void:
	assert_gt(_tile(Vector2i(5, 2)).structures.size(), 0)


## The seam on real data: the east edge of tile (5, 2) and the west edge of (6, 2), each meshed
## from its own reading, have the same vertices and the same normals.
func test_neighbor_tiles_mesh_the_same_edge_on_real_data() -> void:
	var west := _edge(_tile(Vector2i(5, 2)), true)
	var east := _edge(_tile(Vector2i(6, 2)), false)
	assert_eq(west.size(), east.size())
	assert_gt(west.size(), 100)
	for z: float in west:
		assert_true(east.has(z), "a vertex at z %f on both sides" % z)
		assert_almost_eq((west[z][0] as Vector3).distance_to(east[z][0]), 0.0, 0.0001, "position at z %f" % z)
		assert_almost_eq((west[z][1] as Vector3).distance_to(east[z][1]), 0.0, 0.0001, "normal at z %f" % z)


## {z: [position, normal]} of the detail vertices on a tile's east (or west) edge, skirts left out.
func _edge(d: Dictionary, east_edge: bool) -> Dictionary:
	var x: float = _grid.origin(d.t).x + (_grid.size_m if east_edge else 0.0)
	var out := {}
	for c in d.chunks:
		var a: Array = c.detail
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var nodes := (TileLoader.CHUNK_CELLS + 1) ** 2
		for k in nodes:
			if absf(v[k].x - x) < 0.001:
				out[snappedf(v[k].z, 0.01)] = [v[k], n[k]]
	return out
