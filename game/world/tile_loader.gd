class_name TileLoader
extends RefCounted
## Reads one tile of a tiled place and builds everything that can be built without the scene: the
## ground (its own heights, a patch bordered by the neighbors' nodes so normals and grades match
## across edges), terrain chunk arrays at two detail steps with tunnel mouths cut, the cover codes,
## the road raster, lane paint, plain bridge decks and tunnel tubes, building geometry with collider
## faces, and the tree list with its planned layers. Pure data in, pure data out: it runs on a
## worker thread and never touches a node or makes a mesh resource.

const CHUNK_CELLS := 128
const COARSE_STEP := LodPlan.FAR_VIEW_STEP
const BUILDING_TILE_M := 250.0
const COLLIDE_WITHIN_M := 40.0
const SKIRT_MIN_M := 3.0


## {ok, t, heights, cover, road_image, roads, chunks [{detail, coarse, center}], markings [arrays],
## structures [arrays], building_groups [{key, geo}], building_count, colliders [{id, faces, base_y}],
## trees, tree_jobs, patch}. apron: (farthest, clear) of each tunnel mouth's apron (TunnelApron). hides: what a landmark drawn as a model
## replaces: its buildings leave the batch (their colliders stay), its bridge ways lose their drawn slab (they stay roads).
static func read(dir: String, grid: TileGrid, t: Vector2i, clear_height_m: float, min_clear_m: float, apron: Vector2 = Vector2.ZERO, hides: LandmarkHides = null) -> Dictionary:
	var out := {"ok": false, "t": t}
	var n := grid.cells + 1
	var tiles := {}
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var nb := t + Vector2i(dx, dz)
			if grid.is_present(nb):
				var h := _floats(dir.path_join(TileGrid.folder(nb)).path_join("height.bin"))
				if h.size() == n * n:
					tiles[nb] = h
	if not tiles.has(t):
		return out
	var folder := dir.path_join(TileGrid.folder(t))
	var rect := grid.rect(t)
	var patch := TilePatch.build(grid, t, tiles)
	var roads_v: Variant = _json(folder.path_join("roads.json"))
	var cover := FileAccess.get_file_as_bytes(folder.path_join("cover.bin")) if FileAccess.file_exists(folder.path_join("cover.bin")) else PackedByteArray()
	var buildings_v: Variant = _json(folder.path_join("buildings.json"))
	var trees_v: Variant = _json(folder.path_join("trees.json"))
	if not (roads_v is Array and buildings_v is Dictionary and trees_v is Dictionary) or cover.size() != (2 * grid.cells + 1) ** 2:
		return out  # a tile missing any of its files would be "ready" without its roads, decks or bores
	var roads: Array = roads_v
	var ground: Array = roads.filter(func(r: Dictionary) -> bool: return Route.level_of(r) == "ground")
	out.heights = tiles[t]
	out.cover = cover
	out.patch = patch
	out.roads = roads
	out.road_image = RoadMask.bake(ground, rect, grid.spacing * 0.5).to_image()
	var near := TiledHeightField.create(grid)  # this tile and its neighbors: the ground over its tunnels
	for nb: Vector2i in tiles:
		near.add_tile(nb, tiles[nb])
	out.chunks = _chunks(grid, patch, TunnelCut.new(roads, clear_height_m, min_clear_m, near, apron.x, apron.y))
	out.markings = RoadMarkings.build_arrays(ground, patch, rect).values()
	out.structures = []
	for r in roads:
		var tunnel := Route.level_of(r) == "tunnel"
		var ceilings := TunnelRoof.ceilings(r, near, clear_height_m, min_clear_m) if tunnel else PackedFloat32Array()
		var aprons := TunnelApron.of(r, near, apron.x, apron.y) if tunnel else []
		var s := [] if hides != null and hides.hides_way(str(r.id)) else StructureMesh.build(r, ceilings, rect, TunnelRoof.mouth_steps(r, near) if tunnel else Vector2.ZERO, aprons)
		if not s.is_empty():
			out.structures.append(s)
	_buildings(out, buildings_v, patch, ground, hides)
	out.trees = TreeList.from_dict(trees_v)
	out.tree_jobs = Forest.plan(out.trees, rect.get_center())
	out.ok = true
	return out


static func _chunks(grid: TileGrid, patch: HeightField, cut: TunnelCut) -> Array:
	var margin := Callable() if cut.is_empty() else cut.fields
	var out := []
	var per := grid.cells / CHUNK_CELLS
	for cz in per:
		for cx in per:
			var col0 := TilePatch.PAD + cx * CHUNK_CELLS
			var row0 := TilePatch.PAD + cz * CHUNK_CELLS
			var center := patch.node_position(col0 + CHUNK_CELLS / 2, row0 + CHUNK_CELLS / 2)
			out.append({
				"detail": TerrainChunk.build_arrays(patch, col0, row0, CHUNK_CELLS, CHUNK_CELLS, 1, margin),
				"coarse": TerrainChunk.build_arrays(patch, col0, row0, CHUNK_CELLS, CHUNK_CELLS, COARSE_STEP, margin),
				"center": center,
			})
	return out


static func _buildings(out: Dictionary, data: Dictionary, patch: HeightField, ground: Array, hides: LandmarkHides) -> void:
	out.building_groups = []
	out.colliders = []
	out.building_count = data.buildings.size()
	var col := {}
	for i in data.columns.size():
		col[data.columns[i]] = i
	var near := SegmentIndex.new()
	for i in ground.size():
		if ground[i].get("rideable", true):
			var pts := PackedVector2Array()
			for p in ground[i].points:
				pts.append(Vector2(p[0], p[2]))
			near.add_polyline(i, pts)
	var groups := {}  # Vector2i -> BuildingGeometry
	for row in data.buildings:
		var flat: Array = row[col.footprint]
		var fp := []
		for k in range(0, flat.size() - 1, 2):
			fp.append([flat[k], flat[k + 1]])
		if fp.size() < 3:
			continue
		var b := {"id": str(row[col.id]), "kind": str(data.kinds[int(row[col.kind])]), "base_y": float(row[col.base_y]), "height_m": float(row[col.height_m])}
		var center := BuildingBatch.centroid(fp)
		var geo := BuildingGeometry.new()
		var skirt := maxf(SKIRT_MIN_M, b.base_y - BuildingBatch.lowest_ground(fp, patch) + 1.5)
		geo.add(fp, b.height_m, b.base_y, skirt, BuildingBatch.wall_color(b, center), BuildingBatch.roof_color(b, center), BuildingBatch.roof_kind(b, center))
		var key := Vector2i(floori(center.x / BUILDING_TILE_M), floori(center.y / BUILDING_TILE_M))
		if not groups.has(key):
			groups[key] = BuildingGeometry.new()
		if hides == null or not hides.hides_building(b.id):
			BuildingBatch.merge_into(groups[key], geo)
		if not geo.wall_faces.is_empty() and not near.nearest(center, COLLIDE_WITHIN_M + BuildingBatch.radius(fp, center)).is_empty():
			out.colliders.append({"id": b.id, "faces": geo.wall_faces, "base_y": b.base_y})
	for key in groups:
		out.building_groups.append({"key": key, "geo": groups[key]})


static func _floats(path: String) -> PackedFloat32Array:
	if not FileAccess.file_exists(path):
		return PackedFloat32Array()
	return FileAccess.get_file_as_bytes(path).to_float32_array()


## The file's JSON, or null if it is missing or not JSON (quietly: a broken tile fails, it does not log).
static func _json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	return json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
