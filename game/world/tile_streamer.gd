class_name TileStreamer
extends Node
## Keeps the tiles around the rider loaded. Each frame it asks TileStreamPlan which tiles are
## wanted (around the focus and where it will be lookahead seconds on) and which to drop; a worker
## thread reads each new tile (TileLoader: files, parsing, mesh arrays), and the main thread then
## builds it a bounded piece at a time inside Tuning.tile_build_budget_ms (one texture, one mesh, a
## dozen colliders, a few roads, one tree layer per piece). Everything a tile makes stays hidden
## until its last piece, when its ground and roads join the world and its far view hides, all at
## once (TileBook READY). Dropped tiles are taken apart a few nodes per frame. The road under the
## rider is held (TileRoads) so it never vanishes beneath the bike. A ready tile's ground cover
## (TiledCover) is what the bike's off-road surface and the respawn's water check read.

signal tile_event(text: String)

const MAX_LOADS := 2
const COLLIDERS_PER_PIECE := 12
const ROADS_PER_PIECE := 40
const TEARDOWN_PER_FRAME := 24
const DETAIL_VIEW_END_M := LodPlan.DETAIL_VIEW_END_M

var grid: TileGrid
var hf: TiledHeightField
var route: Route
var far: FarLayer
var book := TileBook.new()
var roads := TileRoads.new()
var focus := Vector2.ZERO
var focus_velocity := Vector2.ZERO
## read_ms and build_ms: per tile made ready, the worker's read time and the main thread's build time.
var stats := {"loaded": 0, "unloaded": 0, "failed": 0, "worst_piece_us": 0, "read_ms": [], "build_ms": []}
var last_pump_us := 0  # main-thread time the last frame's streaming took (pieces and teardown)
var hides: LandmarkHides  # what the landmarks drawn as models replace (set before the first tile loads)
var held_back := {}  # test hook: tiles that are not loaded until released (a load that arrives late)

var _dir: String
var _tuning: Tuning
var _stretched: Node3D  # terrain, paint and structures: scaled by the exaggeration
var _plain: Node3D  # buildings, trees, colliders: lifted by their shaders and visual_y
var _noise: Texture2D
var _mutex := Mutex.new()
var _arrived: Array[Dictionary] = []  # worker results not yet picked up
var _tasks := {}  # task id -> true
var _builds: Array[Dictionary] = []  # {t, gen, data, pieces: Array[Callable], next}
var _tiles := {}  # Vector2i -> {ground: Node3D, things: Node3D, bodies: Array, committed: bool, fresh: Array}
var _teardown: Array[Node] = []
var _exaggeration := 1.0


func setup(dir: String, grid_: TileGrid, hf_: TiledHeightField, route_: Route, far_: FarLayer, tuning: Tuning, stretched: Node3D, plain: Node3D, noise: Texture2D) -> void:
	_dir = dir
	grid = grid_
	hf = hf_
	route = route_
	if route.cover == null:
		route.cover = TiledCover.new(grid)
	far = far_
	_tuning = tuning
	_stretched = stretched
	_plain = plain
	_noise = noise


## No worker may still be reading into a streamer that is gone.
func _exit_tree() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()


func _plan() -> TileStreamPlan:
	return TileStreamPlan.new(_tuning.tile_load_m, _tuning.tile_lookahead_s, _tuning.tile_unload_margin_m)


func is_ready(t: Vector2i) -> bool:
	return book.is_ready(t)


## Whether the ground at (x, z) belongs to a ready tile.
func ground_ready(x: float, z: float) -> bool:
	return book.is_ready(grid.tile_of(x, z))


func _process(_dt: float) -> void:
	pump(int(_tuning.tile_build_budget_ms * 1000.0))


## One frame of streaming: plan, start loads, take in results, build pieces within budget_us, tear down.
func pump(budget_us: int) -> void:
	var t0 := Time.get_ticks_usec()
	var plan := _plan()
	for t in plan.to_unload(grid, focus, focus_velocity, book.tiles()):
		_unload(t)
	for t in plan.wanted(grid, focus, focus_velocity):
		if book.state(t) == TileBook.State.NONE and book.loading_count() < MAX_LOADS and not held_back.has(t):
			_start_load(t)
	_take_arrivals()
	while not _builds.is_empty() and Time.get_ticks_usec() - t0 < budget_us:
		var p0 := Time.get_ticks_usec()
		_run_piece()
		stats.worst_piece_us = maxi(stats.worst_piece_us, Time.get_ticks_usec() - p0)
	for i in mini(TEARDOWN_PER_FRAME, _teardown.size()):
		_teardown.pop_back().free()
	last_pump_us = Time.get_ticks_usec() - t0


## Loads everything wanted around p before returning (a jump: start, respawn, drop); the bike
## waits. The focus stays on p meanwhile, whatever else moves it. True if the tile under p is ready;
## false if it failed, is held back or is not a tile of the place (the caller picks another place).
func load_now(p: Vector2) -> bool:
	var dest := grid.tile_of(p.x, p.y)
	while true:
		focus = p
		focus_velocity = Vector2.ZERO
		pump(50000)
		var wanted := _plan().wanted(grid, p, Vector2.ZERO)
		if wanted.all(func(t: Vector2i) -> bool: return book.is_ready(t) or book.state(t) == TileBook.State.FAILED or held_back.has(t)):
			return book.is_ready(dest)
		await get_tree().process_frame
	return false


## Test hook: tile t is dropped if loaded and not loaded again until release(t), so the rider meets
## a tile that is not ready.
func hold_back(t: Vector2i) -> void:
	held_back[t] = true
	if book.state(t) != TileBook.State.NONE:
		_unload(t)


func release(t: Vector2i) -> void:
	held_back.erase(t)


## The rider is on road id ("" for the ground); a road no tile holds any more goes once left.
func hold_road(id: String) -> void:
	for gone in roads.hold(id):
		route.remove_road(gone)


func apply_exaggeration(e: float) -> void:
	_exaggeration = e
	for t in _tiles:
		for b: Array in _tiles[t].bodies:
			(b[0] as Node3D).position.y = b[1] * e


func _start_load(t: Vector2i) -> void:
	var gen := book.request(t)
	var clear := Vector2(_tuning.tunnel_clear_height_m, _tuning.tunnel_min_clear_m)
	var apron := Vector2(_tuning.tunnel_apron_max_m, _tuning.tunnel_apron_clear_m)
	var id := WorkerThreadPool.add_task(_work.bind(t, gen, clear, apron, hides), false, "tile %s" % t)
	_tasks[id] = true
	tile_event.emit("request %d_%d" % [t.x, t.y])


## Worker thread: read and build arrays, then hand the result over.
func _work(t: Vector2i, gen: int, clear: Vector2, apron: Vector2, hidden: LandmarkHides) -> void:  # clear: (default clear height, minimum); apron: (most, clear)
	var t0 := Time.get_ticks_usec()
	var data := TileLoader.read(_dir, grid, t, clear.x, clear.y, apron, hidden)
	data.read_ms = (Time.get_ticks_usec() - t0) / 1000.0
	data.gen = gen
	_mutex.lock()
	_arrived.append(data)
	_mutex.unlock()


func _take_arrivals() -> void:
	for id in _tasks.keys():
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			_tasks.erase(id)
	_mutex.lock()
	var got := _arrived
	_arrived = []
	_mutex.unlock()
	for data in got:
		var t: Vector2i = data.t
		if not book.arrived(t, data.gen, data.ok):
			continue  # dropped (or dropped and asked for again) while it was read
		if not data.ok:
			stats.failed += 1
			tile_event.emit("failed %d_%d" % [t.x, t.y])
			continue
		_builds.append({"t": t, "gen": data.gen, "pieces": _pieces(data), "next": 0, "read_ms": data.read_ms, "main_us": 0})


func _run_piece() -> void:
	var job: Dictionary = _builds[0]
	var pieces: Array = job.pieces
	var t0 := Time.get_ticks_usec()
	(pieces[job.next] as Callable).call()
	job.main_us += Time.get_ticks_usec() - t0
	job.next += 1
	if job.next >= pieces.size():
		_builds.pop_front()
		stats.read_ms.append(job.read_ms)
		stats.build_ms.append(job.main_us / 1000.0)


## The main-thread work for one tile, in order, each piece small.
func _pieces(d: Dictionary) -> Array[Callable]:
	var t: Vector2i = d.t
	var out: Array[Callable] = []
	out.append(func() -> void: _begin(t, d))
	for c in d.chunks:
		out.append(func() -> void: _chunk(t, c))
	for m in d.markings:
		out.append(func() -> void: _mesh(_tiles[t].ground, m, Look.marking_material(), 0.0, WorldBuilder.MARKING_VISIBLE_M))
	for s in d.structures:
		out.append(func() -> void: _mesh(_tiles[t].ground, s, Look.vertex_color_material(Look.EXAG_NONE, false, false), 0.0, 0.0))
	for g in d.building_groups:
		out.append(func() -> void: _building_group(t, g))
	for i in range(0, d.colliders.size(), COLLIDERS_PER_PIECE):
		out.append(func() -> void: _colliders(t, d.colliders.slice(i, i + COLLIDERS_PER_PIECE)))
	out.append(func() -> void: _forest(t, d))
	for k in d.tree_jobs.size():
		out.append(func() -> void: (_tiles[t].forest as Forest).run_next())
	out.append(func() -> void: _tiles[t].fresh = roads.add_tile(t, d.roads))
	for i in range(0, maxi(d.roads.size(), 1), ROADS_PER_PIECE):
		out.append(func() -> void: _add_roads(t, ROADS_PER_PIECE))
	out.append(func() -> void: _commit(t, d))
	return out


func _begin(t: Vector2i, d: Dictionary) -> void:
	var ground := Node3D.new()
	ground.name = "Tile_%d_%d" % [t.x, t.y]
	ground.visible = false
	_stretched.add_child(ground)
	var things := Node3D.new()
	things.name = ground.name
	things.visible = false
	_plain.add_child(things)
	var cover := ImageTexture.create_from_image(Image.create_from_data(2 * grid.cells + 1, 2 * grid.cells + 1, false, Image.FORMAT_R8, d.cover))
	var o := grid.origin(t)
	var px := grid.spacing * 0.5
	var road_tex := ImageTexture.create_from_image(d.road_image)
	var size := (2 * grid.cells + 1) * px
	var mat := Look.terrain_material(cover, Vector3(o.x, o.y, px), road_tex, _noise, Vector4(o.x - 0.5 * px, o.y - 0.5 * px, size, size))
	_tiles[t] = {"ground": ground, "things": things, "bodies": [], "committed": false, "fresh": [], "mat": mat, "forest": null,
		"buildings": d.building_count, "trees": d.trees.size()}


func _chunk(t: Vector2i, c: Dictionary) -> void:
	var mat: Material = _tiles[t].mat
	_mesh(_tiles[t].ground, c.detail, mat, 0.0, DETAIL_VIEW_END_M)
	_mesh(_tiles[t].ground, c.coarse, mat, DETAIL_VIEW_END_M, 0.0)


func _mesh(parent: Node3D, arrays: Array, mat: Material, begin: float, end: float) -> void:
	if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = TerrainChunk.to_mesh(arrays)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	parent.add_child(mi)


func _building_group(t: Vector2i, g: Dictionary) -> void:
	var geo: BuildingGeometry = g.geo
	var mesh := ArrayMesh.new()
	geo.walls.add_to(mesh)
	var wall_surfaces := mesh.get_surface_count()
	geo.roofs.add_to(mesh)
	if mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if wall_surfaces > 0:
		mi.set_surface_override_material(0, Look.wall_material())
	if mesh.get_surface_count() > wall_surfaces:
		mi.set_surface_override_material(wall_surfaces, Look.vertex_color_material(Look.EXAG_VERTEX, true, true))
	mi.extra_cull_margin = BuildingBatch.CULL_MARGIN_M
	mi.visibility_range_end = BuildingBatch.VISIBLE_M
	_tiles[t].things.add_child(mi)


func _colliders(t: Vector2i, list: Array) -> void:
	for c in list:
		var body := StaticBody3D.new()
		body.name = "B" + str(c.id)
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(c.faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		body.position.y = c.base_y * _exaggeration
		_tiles[t].things.add_child(body)
		_tiles[t].bodies.append([body, float(c.base_y)])


func _forest(t: Vector2i, d: Dictionary) -> void:
	var forest := Forest.new()
	forest.name = "Forest"
	_tiles[t].things.add_child(forest)
	forest.setup(d.patch, d.trees, d.tree_jobs)
	_tiles[t].forest = forest


func _add_roads(t: Vector2i, n: int) -> void:
	var fresh: Array = _tiles[t].fresh
	for i in mini(n, fresh.size()):
		route.add_road(fresh.pop_back())


## The tile's last piece: ground and roads join the world and everything it made shows, at once.
func _commit(t: Vector2i, d: Dictionary) -> void:
	_add_roads(t, _tiles[t].fresh.size())
	hf.add_tile(t, d.heights)
	route.cover.add_tile(t, d.cover)
	_tiles[t].committed = true
	_tiles[t].ground.visible = true
	_tiles[t].things.visible = true
	if far != null:
		far.set_near_ready(t, true)
	book.built(t, book.generation(t))
	stats.loaded += 1
	tile_event.emit("ready %d_%d" % [t.x, t.y])


## {tiles, buildings, trees} of the ready tiles.
func loaded_counts() -> Dictionary:
	var out := {"tiles": 0, "buildings": 0, "trees": 0}
	for t in _tiles:
		if _tiles[t].committed:
			out.tiles += 1
			out.buildings += _tiles[t].buildings
			out.trees += _tiles[t].trees
	return out


func _unload(t: Vector2i) -> void:
	var was := book.unload(t)
	_builds = _builds.filter(func(j: Dictionary) -> bool: return j.t != t)
	if _tiles.has(t):
		var tile: Dictionary = _tiles[t]
		for road in tile.fresh:  # roads it took on but had not yet added: add them so removal is uniform
			route.add_road(road)
		tile.fresh = []
		for id in roads.remove_tile(t):
			route.remove_road(id)
		if tile.committed:
			hf.remove_tile(t)
			route.cover.remove_tile(t)
		for node: Node3D in [tile.ground, tile.things]:
			node.visible = false
			_teardown.push_front(node)  # each root goes last, once its pieces are gone
			_queue_teardown(node)
		_tiles.erase(t)
	if far != null:
		far.set_near_ready(t, false)
	if was != TileBook.State.NONE:
		stats.unloaded += 1
		tile_event.emit("unload %d_%d" % [t.x, t.y])


## Every node under root, deepest last in the list, so freeing from the back takes leaves first.
func _queue_teardown(root: Node) -> void:
	for child in root.get_children():
		_teardown.append(child)
		_queue_teardown(child)
