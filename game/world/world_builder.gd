class_name WorldBuilder
extends Node3D
## Builds the world for one data folder, a piece at a time across frames so a loading screen can
## show: terrain chunks (detail by LOD plan), the sea, roads painted into the ground plus lane
## markings, batched buildings with colliders, forest, the bridge landmark and a distant backdrop.
## Heights stay true everywhere; the picture alone is stretched by terrain_exaggeration, in exactly
## one place: visual_y(). Terrain and markings sit under one node whose Y scale is that factor;
## buildings, trees and the bridge are never stretched: their shaders lift their bases by the same
## factor (look_exag), and building colliders are moved with visual_y(). All follow the slider live.
##
## A tiled place (meta.json has "tiles") is built differently, behind the same fields: the far view
## once (FarLayer), then a TileStreamer that keeps the near tiles around the rider loaded; the height
## field is a TiledHeightField and the route holds the loaded tiles' roads and no loop.

signal progress(text: String, fraction: float)
## Emitted once every terrain block and tree tile exists (the far ones are meshed after the world is rideable).
signal world_complete

const CHUNK_CELLS := 48
## Terrain blocks within this distance of the start are meshed before the ride begins.
const TERRAIN_FIRST_RADIUS_M := 600.0
const ROAD_PIXEL_M := 1.5
const SEA_SIZE_M := 24000.0
const SEA_CELLS := 120
const MARKING_VISIBLE_M := 320.0
const MAIN_ROAD_SKIP := ["service", "footway", "path", "cycleway", "track"]

var height_field: HeightField
var route: Route
var data_dir: String
var meta: Dictionary
var look_rig: LookRig
var road_mask: RoadMask
var ground_mask: GroundMask
var _cover_grid: Vector3  # first cover node (x, z) and spacing
var buildings: BuildingBatch
var stats := {}  # build timings, for the launch report
var _tuning: Tuning
var _stretched: Node3D  # terrain + markings
var _noise: Texture2D
var _height_tex: Texture2D
var _height_rect: Vector4  # where _height_tex lies (the sea shades its shore from it)
var _terrain_parent: Node3D
var _terrain_mat: Material
var _terrain_queue: Array = []  # blocks not yet meshed, nearest the start first
var world_done := false
var forest_node: Forest
var streamer: TileStreamer  # tiled places only
var far_layer: FarLayer
var landmarks: Landmarks  # tiled place with landmarks only
var landmark_way := Tuning.LANDMARK_WAY_DEFAULT  # --landmarks: plain, modeled or generated


## Returns false if the data folder is missing or unreadable. A tiled place starts at start_hint
## if one is given, else at meta.json "start" [x, z], else the middle of its tiles.
func build(dir: String, tuning: Tuning, start_hint: Variant = null) -> bool:
	data_dir = dir
	_tuning = tuning
	var m: Variant = _read_json("meta.json")
	if m is Dictionary and m.has("tiles"):
		meta = m
		return await _build_tiled(start_hint)
	var t0 := Time.get_ticks_msec()
	height_field = HeightField.load_dir(dir)
	route = Route.load_dir(dir)
	meta = _read_json("meta.json") if height_field != null else {}
	if height_field == null or route == null:
		return false
	look_rig = LookRig.new()
	add_child(look_rig)
	look_rig.setup(self, tuning)
	_stretched = Node3D.new()
	_stretched.name = "Stretched"
	add_child(_stretched)
	progress.emit("Reading the map", 0.02)
	await get_tree().process_frame
	_bake_textures()
	stats.bake_ms = Time.get_ticks_msec() - t0
	await _build_terrain()
	stats.terrain_ms = Time.get_ticks_msec() - t0
	_build_sea()
	progress.emit("Painting the roads", 0.55)
	await get_tree().process_frame
	_build_markings()
	progress.emit("Raising buildings", 0.65)
	await get_tree().process_frame
	_build_buildings()
	stats.buildings_ms = Time.get_ticks_msec() - t0
	progress.emit("Planting the forest", 0.8)
	await get_tree().process_frame
	_build_forest()
	stats.forest_ms = Time.get_ticks_msec() - t0
	_build_landmarks()
	tuning.changed.connect(apply_tuning)
	apply_tuning()
	stats.total_ms = Time.get_ticks_msec() - t0
	progress.emit("Ready", 1.0)
	finish_world()
	return true


## The one place that turns a true height into a displayed height.
func visual_y(true_y: float) -> float:
	return true_y * _tuning.terrain_exaggeration


func apply_tuning() -> void:
	_stretched.scale.y = _tuning.terrain_exaggeration
	if buildings != null:
		buildings.apply_exaggeration(_tuning.terrain_exaggeration)
	if streamer != null:
		streamer.apply_exaggeration(_tuning.terrain_exaggeration)


## Whether the bike may ride at (x, z): always on a single-grid place; on a tiled one, only on a ready tile.
func ground_ready(x: float, z: float) -> bool:
	return streamer == null or streamer.ground_ready(x, z)


func _build_tiled(start_hint: Variant) -> bool:
	var t0 := Time.get_ticks_msec()
	var grid := TileGrid.from_meta(meta.tiles)
	if grid.present().is_empty():
		return false
	var thf := TiledHeightField.create(grid)
	height_field = thf
	route = Route.from_data([], {}, [], grid.bounds())
	look_rig = LookRig.new()
	add_child(look_rig)
	look_rig.setup(self, _tuning)
	_stretched = Node3D.new()
	_stretched.name = "Stretched"
	add_child(_stretched)
	var plain := Node3D.new()
	plain.name = "Tiles"
	add_child(plain)
	progress.emit("Reading the map", 0.02)
	await get_tree().process_frame
	_noise = _noise_texture()
	far_layer = FarLayer.load_dir(data_dir, meta)
	if far_layer != null:
		thf.coarse = far_layer.height
		var far_parent := Node3D.new()
		far_parent.name = "Far"
		_stretched.add_child(far_parent)
		far_layer.build(data_dir, meta, grid, far_parent, far_parent, _plain_ground_material())
		var fh := far_layer.height
		var himg := Image.create_from_data(fh.cols, fh.rows, false, Image.FORMAT_RF, fh.heights.to_byte_array())
		himg.convert(Image.FORMAT_RH)
		_height_tex = ImageTexture.create_from_image(himg)
		_height_rect = Vector4(fh.x0 - 0.5 * fh.spacing, fh.z0 - 0.5 * fh.spacing, fh.cols * fh.spacing, fh.rows * fh.spacing)
		_build_sea()
	stats.far_ms = Time.get_ticks_msec() - t0
	_build_landmark_nodes()
	streamer = TileStreamer.new()
	streamer.name = "Streamer"
	streamer.hides = landmarks.hides() if landmarks != null else null
	add_child(streamer)
	streamer.setup(data_dir, grid, thf, route, far_layer, _tuning, _stretched, plain, _noise)
	var start := _tiled_start(grid, start_hint)
	progress.emit("Loading the tiles around the start", 0.3)
	if not await streamer.load_now(start):
		start = await _fallback_start(grid, start)
		if start == Vector2.INF:
			return false
	var hit := route.start_hit(start.x, start.y)
	if hit != null:
		route.set_start(Vector3(hit.x, hit.y, hit.z), hit.heading)
	else:
		route.set_start(Vector3(start.x, thf.height_at(start.x, start.y), start.y), 0.0)
	_tuning.changed.connect(apply_tuning)
	apply_tuning()
	stats.total_ms = Time.get_ticks_msec() - t0
	stats.tiles = streamer.stats.loaded
	progress.emit("Ready", 1.0)
	world_done = true
	return true


## One world-level node per landmark, before any tile loads (the tiles ask what the models hide).
func _build_landmark_nodes() -> void:
	if data_dir.get_file() != Tuning.LANDMARK_PLACE:
		return
	landmarks = Landmarks.new()
	landmarks.name = "Landmarks"
	add_child(landmarks)
	landmarks.setup(LandmarkSpec.load_all(Tuning.LANDMARKS_FILE), landmark_way, _tuning)


func _tiled_start(grid: TileGrid, start_hint: Variant) -> Vector2:
	if start_hint is Vector2:
		return start_hint
	if meta.has("start"):
		return Vector2(meta.start[0], meta.start[1])
	var lo := Vector2(INF, INF)
	var hi := -lo
	for t in grid.present():
		lo = lo.min(grid.origin(t))
		hi = hi.max(grid.origin(t) + Vector2(grid.size_m, grid.size_m))
	return (lo + hi) * 0.5


## The middle of the nearest present tile to `from` whose ground loads; Vector2.INF if none does.
func _fallback_start(grid: TileGrid, from: Vector2) -> Vector2:
	var centers: Array = grid.present().map(func(t: Vector2i) -> Vector2: return grid.rect(t).get_center())
	centers.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_to(from) < b.distance_to(from))
	for c: Vector2 in centers:
		push_warning("The start's tile did not load; trying (%.0f, %.0f)" % [c.x, c.y])
		if await streamer.load_now(c):
			return c
	return Vector2.INF


## The terrain look with no cover or road data: plain ground, for the far view.
func _plain_ground_material() -> Material:
	var cover := ImageTexture.create_from_image(Image.create_from_data(1, 1, false, Image.FORMAT_R8, PackedByteArray([0])))
	var roads := ImageTexture.create_from_image(Image.create_from_data(1, 1, false, Image.FORMAT_RG8, PackedByteArray([255, 0])))
	return Look.terrain_material(cover, Vector3(0, 0, 1000000.0), roads, _noise, Vector4(-1e6, -1e6, 2e6, 2e6))


func _read_json(file: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join(file)))


func _bake_textures() -> void:
	var hf := height_field
	var cg: Dictionary = meta.get("cover", {"x0": hf.x0, "z0": hf.z0, "spacing_m": hf.spacing, "cols": hf.cols, "rows": hf.rows})
	ground_mask = GroundMask.load_dir(data_dir, Vector2(cg.x0, cg.z0), cg.spacing_m, int(cg.cols), int(cg.rows))
	_cover_grid = Vector3(cg.x0, cg.z0, cg.spacing_m)
	var bounds := Rect2(hf.x0, hf.z0, (hf.cols - 1) * hf.spacing, (hf.rows - 1) * hf.spacing)
	road_mask = RoadMask.bake(route.roads, bounds, ROAD_PIXEL_M)
	_noise = _noise_texture()
	_height_rect = _ground_rect()
	var himg := Image.create_from_data(hf.cols, hf.rows, false, Image.FORMAT_RF, hf.heights.to_byte_array())
	himg.convert(Image.FORMAT_RH)
	_height_tex = ImageTexture.create_from_image(himg)


static func _noise_texture() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.02
	noise.fractal_octaves = 4
	noise.seed = 11
	var nimg := noise.get_seamless_image(256, 256)
	nimg.generate_mipmaps()
	return ImageTexture.create_from_image(nimg)


func _ground_rect() -> Vector4:
	var hf := height_field
	return Vector4(hf.x0 - 0.5 * hf.spacing, hf.z0 - 0.5 * hf.spacing, hf.cols * hf.spacing, hf.rows * hf.spacing)


func _build_terrain() -> void:
	var hf := height_field
	var road_rect := Vector4(road_mask.origin.x - 0.5 * ROAD_PIXEL_M, road_mask.origin.y - 0.5 * ROAD_PIXEL_M, road_mask.width * ROAD_PIXEL_M, road_mask.height * ROAD_PIXEL_M)
	var road_tex := ImageTexture.create_from_image(road_mask.to_image())
	var cover := ImageTexture.create_from_image(ground_mask.code_image())
	_terrain_mat = Look.terrain_material(cover, _cover_grid, road_tex, _noise, road_rect)
	_terrain_parent = Node3D.new()
	_terrain_parent.name = "Terrain"
	_stretched.add_child(_terrain_parent)
	var main := _chunks_with_main_roads()
	var chunk_rows := ceili((hf.rows - 1.0) / CHUNK_CELLS)
	var chunk_cols := ceili((hf.cols - 1.0) / CHUNK_CELLS)
	var blocks := {}  # LodPlan.group_key -> [chunk specs]
	for cr in chunk_rows:
		for cc in chunk_cols:
			var col0 := cc * CHUNK_CELLS
			var row0 := cr * CHUNK_CELLS
			var cx := mini(CHUNK_CELLS, hf.cols - 1 - col0)
			var cz := mini(CHUNK_CELLS, hf.rows - 1 - row0)
			var center := hf.node_position(col0 + cx / 2, row0 + cz / 2)
			var dist := route.route_distance(center.x, center.y) - CHUNK_CELLS * hf.spacing * 0.5
			var spec := {
				"col0": col0, "row0": row0, "cx": cx, "cz": cz, "center": center,
				"step": LodPlan.fit_step(LodPlan.step_for(dist, main.has(cr * 1000 + cc)), cx, cz),
				"far_step": LodPlan.far_view_step(cx, cz),
			}
			var key := LodPlan.group_key(cc, cr)
			if not blocks.has(key):
				blocks[key] = []
			blocks[key].append(spec)
	var start := route.point_at(0.0)
	var start_xz := Vector2(start.x, start.z)
	var ordered: Array = blocks.values()
	ordered.sort_custom(func(a: Array, b: Array) -> bool: return _block_distance(a, start_xz) < _block_distance(b, start_xz))
	var apron := MeshInstance3D.new()
	apron.name = "Apron"
	apron.mesh = TerrainChunk.build_apron(hf)
	apron.material_override = _terrain_mat
	apron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_terrain_parent.add_child(apron)
	stats.terrain_triangles = 0
	_terrain_queue = ordered
	var first := 0
	while first < ordered.size() and _block_distance(ordered[first], start_xz) <= TERRAIN_FIRST_RADIUS_M:
		first += 1
	for i in first:
		_build_terrain_block(_terrain_queue.pop_front())
		progress.emit("Shaping the ground", 0.05 + 0.5 * float(i + 1) / maxi(first, 1))
		await get_tree().process_frame


## Meshes the rest of the ground (one block per frame), then the far buildings and trees, nearest the start
## first, so the world is rideable long before the far hills are done. Emits world_complete.
func finish_world() -> void:
	while not _terrain_queue.is_empty():
		_build_terrain_block(_terrain_queue.pop_front())
		await get_tree().process_frame
	if buildings != null:
		await buildings.finish()
	if forest_node != null:
		await forest_node.finish()
	world_done = true
	world_complete.emit()


func _block_distance(specs: Array, from: Vector2) -> float:
	var sum := Vector2.ZERO
	for spec in specs:
		sum += spec.center
	return (sum / specs.size()).distance_to(from)


func _build_terrain_block(specs: Array) -> void:
	var hf := height_field
	var detail: Array = []
	var far: Array = []
	var split := false
	for spec in specs:
		var mesh := TerrainChunk.build_mesh(hf, spec.col0, spec.row0, spec.cx, spec.cz, spec.step)
		detail.append(mesh)
		far.append(mesh if spec.far_step <= spec.step else TerrainChunk.build_mesh(hf, spec.col0, spec.row0, spec.cx, spec.cz, spec.far_step))
		split = split or spec.far_step > spec.step
		stats.terrain_triangles += (spec.cx / spec.step) * (spec.cz / spec.step) * 2
	_add_chunk(_terrain_parent, TerrainChunk.merge(detail), _terrain_mat, 0.0, LodPlan.DETAIL_VIEW_END_M if split else 0.0)
	if split:
		_add_chunk(_terrain_parent, TerrainChunk.merge(far), _terrain_mat, LodPlan.DETAIL_VIEW_END_M, 0.0)


## One terrain block mesh, drawn between `begin` and `end` meters from the camera (end 0: no limit).
## Terrain does not cast shadows: the banded sun already shades the slopes, and the shadow pass
## would draw every chunk twice more.
func _add_chunk(parent: Node3D, mesh: ArrayMesh, mat: Material, begin: float, end: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	parent.add_child(mi)


## Chunk keys (row * 1000 + col) crossed by a road wide enough to be a real street.
func _chunks_with_main_roads() -> Dictionary:
	var out := {}
	var hf := height_field
	var span := CHUNK_CELLS * hf.spacing
	for road in route.roads:
		if MAIN_ROAD_SKIP.has(road.kind):
			continue
		var pts: Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][2])
			var b := Vector2(pts[i + 1][0], pts[i + 1][2])
			var n := maxi(1, ceili(a.distance_to(b) / 20.0))
			for k in n + 1:
				var p := a.lerp(b, float(k) / n)
				var cc := clampi(floori((p.x - hf.x0) / span), 0, ceili((hf.cols - 1.0) / CHUNK_CELLS) - 1)
				var cr := clampi(floori((p.y - hf.z0) / span), 0, ceili((hf.rows - 1.0) / CHUNK_CELLS) - 1)
				out[cr * 1000 + cc] = true
	return out


func _build_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SEA_SIZE_M, SEA_SIZE_M)
	plane.subdivide_width = SEA_CELLS
	plane.subdivide_depth = SEA_CELLS
	var mi := MeshInstance3D.new()
	mi.name = "Sea"
	mi.mesh = plane
	mi.material_override = Look.water_material(_height_tex, _noise, _height_rect)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_markings() -> void:
	var parent := Node3D.new()
	parent.name = "Markings"
	_stretched.add_child(parent)
	var tiles := RoadMarkings.build(route.roads, height_field)
	for key in tiles:
		var mi := MeshInstance3D.new()
		mi.mesh = tiles[key]
		mi.material_override = Look.marking_material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = MARKING_VISIBLE_M
		parent.add_child(mi)


func _build_buildings() -> void:
	var list: Variant = _read_json("buildings.json")
	if not list is Array:
		return
	buildings = BuildingBatch.new()
	buildings.name = "Buildings"
	add_child(buildings)
	var hf := height_field
	var start := route.point_at(0.0)
	buildings.build(list, route, hf, Vector2(start.x, start.z))


func _build_forest() -> void:
	var forest := Forest.new()
	forest.name = "Forest"
	add_child(forest)
	var start := route.point_at(0.0)
	forest.build(height_field, TreeList.load_dir(data_dir), Vector2(start.x, start.z))
	stats.trees = forest.count
	forest_node = forest


func _build_landmarks() -> void:
	add_child(BridgeLandmark.build(GeoLocal.new(meta.origin_lat, meta.origin_lon)))
	add_child(Backdrop.build())
