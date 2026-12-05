class_name Forest
extends Node3D
## The trees: Monterey cypress, pine and blue gum in the wood areas, sparse specimen trees and
## shrubs on grass, rows along some streets. Scattered deterministically, none near a road or
## inside a building. Drawn with MultiMesh at three levels of detail (TreeLodPlan): per 125 m tile
## and kind a full outlined model near and a cheap one in the middle distance, and per 250 m tile
## one shared far crown for every kind. Lifted with the exaggeration in the shader, never stretched.

const WOOD_SPACING_M := 6.6
const WOOD_FILL := 0.9
const GRASS_SPACING_M := 18.0
const ROAD_CLEAR_M := 4.0
const STREET_ROW_EVERY_M := 15.0
const STREET_KINDS := ["residential", "tertiary", "living_street", "unclassified"]
const SEED := 4242
const SIZE_MIN := 0.85
const SIZE_SPREAD := 0.3
const CANOPY_HEADROOM_M := 36.0  # tallest tree, for culling boxes
## Tiles this close to the start are meshed before the ride begins; the others after, within a frame budget.
const FIRST_RADIUS_M := 700.0
const FRAME_BUDGET_US := 6000
const MAX_EXAGGERATION := 1.5  # top of the terrain_exaggeration slider

var count := 0
var _hf: HeightField
var _queue: Array[Dictionary] = []  # tile layers not yet meshed, nearest the start first


## Trees within FIRST_RADIUS_M of `start` get their meshes now; the rest are queued for finish().
func build(hf: HeightField, road_mask: RoadMask, ground: GroundMask, groves: GroveMask, footprints: FootprintMask, roads: Array, start: Vector2) -> void:
	var bounds := Rect2(hf.x0, hf.z0, (hf.cols - 1) * hf.spacing, (hf.rows - 1) * hf.spacing)
	var trees := _scatter(bounds, hf, road_mask, ground, groves, footprints)
	_add_street_rows(trees, roads, road_mask, footprints, hf)
	count = trees.size()
	var near_tiles := {}
	var far_tiles := {}
	for t in trees:
		var p := Vector2(t.x, t.z)
		_bucket(near_tiles, TreeLodPlan.tile_key(p, TreeLodPlan.NEAR_TILE_M), t)
		if t.kind != TreeModels.Kind.SHRUB:
			_bucket(far_tiles, TreeLodPlan.tile_key(p, TreeLodPlan.FAR_TILE_M), t)
	var jobs: Array[Dictionary] = []
	for key in near_tiles:
		var by_kind := {}
		for t in near_tiles[key]:
			_bucket(by_kind, t.kind, t)
		var center := TreeLodPlan.tile_center(key, TreeLodPlan.NEAR_TILE_M)
		for kind in by_kind:
			for lod in [TreeLodPlan.Lod.NEAR, TreeLodPlan.Lod.MID]:
				jobs.append({"key": key, "lod": lod, "trees": by_kind[kind], "kind": kind, "d": center.distance_to(start)})
	for key in far_tiles:
		var center := TreeLodPlan.tile_center(key, TreeLodPlan.FAR_TILE_M)
		jobs.append({"key": key, "lod": TreeLodPlan.Lod.FAR, "trees": far_tiles[key], "kind": -1, "d": center.distance_to(start)})
	jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.d < b.d)
	_hf = hf
	_queue = jobs
	while not _queue.is_empty() and _queue[0].d <= FIRST_RADIUS_M:
		_run(_queue.pop_front())


## Meshes the queued tiles, nearest first, a few milliseconds of work per frame.
func finish() -> void:
	while not _queue.is_empty():
		var t0 := Time.get_ticks_usec()
		while not _queue.is_empty() and Time.get_ticks_usec() - t0 < FRAME_BUDGET_US:
			_run(_queue.pop_front())
		await get_tree().process_frame


func _run(job: Dictionary) -> void:
	_add_layer(job.key, job.lod, job.trees, job.kind, _hf)


func _scatter(bounds: Rect2, hf: HeightField, road_mask: RoadMask, ground: GroundMask, groves: GroveMask, footprints: FootprintMask) -> Array:
	var blocked := func(x: float, z: float) -> bool:
		return road_mask.edge_distance_at(x, z) < ROAD_CLEAR_M or footprints.covers(x, z) or hf.height_at(x, z) < 0.6
	var wood_density := func(x: float, z: float) -> float:
		var open_ground := ground.value_at(x, z, 1) == 0 and ground.value_at(x, z, 2) == 0 and ground.value_at(x, z, 3) == 0
		var implied := float(groves.value_at(x, z)) / 255.0 if open_ground and not BuildingBatch.is_city(x, z) else 0.0
		return WOOD_FILL * maxf(float(ground.value_at(x, z, 0)) / 255.0, implied)
	var grass_density := func(x: float, z: float) -> float:
		var wood := maxi(ground.value_at(x, z, 0), groves.value_at(x, z))
		if wood > 0 or ground.value_at(x, z, 1) > 0 or ground.value_at(x, z, 2) > 0:
			return 0.0
		return 0.30 if ground.value_at(x, z, 3) == 0 else 0.12
	var out: Array = []
	var tile := TreeLodPlan.NEAR_TILE_M
	for tz in range(floori(bounds.position.y / tile), floori(bounds.end.y / tile) + 1):
		for tx in range(floori(bounds.position.x / tile), floori(bounds.end.x / tile) + 1):
			var rect := Rect2(tx * tile, tz * tile, tile, tile).intersection(bounds)
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			for p in TreeScatter.scatter(rect, SEED, WOOD_SPACING_M, wood_density, blocked):
				out.append(_tree(p, _forest_kind(p.x, p.y, p.z), 7.3))
			for p in TreeScatter.scatter(rect, SEED + 1, GRASS_SPACING_M, grass_density, blocked):
				var kind := TreeModels.Kind.SHRUB if p.z > 0.55 else (TreeModels.Kind.CYPRESS if p.z < 0.25 else TreeModels.Kind.STREET)
				out.append(_tree(p, kind, 5.1))
	return out


func _add_street_rows(trees: Array, roads: Array, road_mask: RoadMask, footprints: FootprintMask, hf: HeightField) -> void:
	var blocked := func(x: float, z: float) -> bool:
		return road_mask.edge_distance_at(x, z) < ROAD_CLEAR_M or footprints.covers(x, z) or hf.height_at(x, z) < 0.6
	for road in roads:
		if not STREET_KINDS.has(road.kind) or road.id.hash() % 3 != 0:
			continue
		var line := PackedVector2Array()
		for p in road.points:
			line.append(Vector2(p[0], p[2]))
		var offset := float(road.width_m) * 0.5 + ROAD_CLEAR_M
		for p in TreeScatter.along(line, STREET_ROW_EVERY_M, offset, blocked):
			trees.append(_tree(p, TreeModels.Kind.STREET, 3.7))


static func _tree(p: Vector3, kind: int, size_salt: float) -> Dictionary:
	return {"x": p.x, "z": p.y, "kind": kind, "r": p.z, "s": SIZE_MIN + SIZE_SPREAD * fposmod(p.z * size_salt, 1.0)}


static func _bucket(into: Dictionary, key: Variant, item: Variant) -> void:
	if not into.has(key):
		into[key] = []
	into[key].append(item)


func _forest_kind(x: float, z: float, r: float) -> int:
	var patch := fposmod(float(floori(x / 95.0) * 7919 + floori(z / 95.0) * 104729) * 0.0173, 1.0)
	var gum_share := 0.55 if patch > 0.72 else 0.12
	var pine_share := 0.30 if patch < 0.35 else 0.12
	if r < gum_share:
		return TreeModels.Kind.EUCALYPTUS
	if r < gum_share + pine_share:
		return TreeModels.Kind.PINE
	return TreeModels.Kind.CYPRESS


## One MultiMesh: `trees` of one kind at NEAR or MID, or of every kind (kind -1) at FAR.
func _add_layer(key: Vector2i, lod: int, trees: Array, kind: int, hf: HeightField) -> void:
	var far := lod == TreeLodPlan.Lod.FAR
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = TreeModels.far_mesh() if far else TreeModels.mesh(kind, lod)
	mm.instance_count = trees.size()
	var buf := PackedFloat32Array()
	buf.resize(trees.size() * 16)
	var y_lo := INF
	var y_hi := -INF
	for i in trees.size():
		var t: Dictionary = trees[i]
		var y: float = hf.height_at(t.x, t.z) - 0.25
		y_lo = minf(y_lo, y)
		y_hi = maxf(y_hi, y)
		var tint: float = 0.88 + 0.22 * fposmod(t.r * 13.7, 1.0)
		var scale := Vector2(t.s, t.s)
		var color := Color(tint, tint * (0.96 + 0.08 * fposmod(t.r * 3.3, 1.0)), tint * 0.97)
		if far:
			scale = TreeModels.far_scale(t.kind, t.s)
			color = TreeModels.far_color(t.kind) * color
		_put(buf, i, Vector3(t.x, y, t.z), t.r * 97.0, scale, color)
	mm.buffer = buf
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.name = "Trees_%d_%d_%s%s" % [key.x, key.y, TreeLodPlan.Lod.keys()[lod], "" if far else "_k%d" % kind]
	mi.material_override = Look.tree_material(lod == TreeLodPlan.Lod.NEAR)
	var size := TreeLodPlan.tile_m(lod)
	var pad := 16.0
	var lift := maxf(y_hi, 0.0) * (MAX_EXAGGERATION - 1.0)
	var box := AABB(Vector3(key.x * size - pad, y_lo - 5.0, key.y * size - pad), Vector3(size + 2.0 * pad, y_hi - y_lo + 5.0 + CANOPY_HEADROOM_M + lift, size + 2.0 * pad))
	_place(mi, lod, box)
	match lod:
		TreeLodPlan.Lod.NEAR:
			# near trees cast their shadow from the cheap model: the toon bands hide the difference
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var proxy := MultiMeshInstance3D.new()
			proxy.multimesh = mm.duplicate()
			proxy.multimesh.mesh = TreeModels.mesh(kind, TreeLodPlan.Lod.MID)
			proxy.name = mi.name + "_shadow"
			proxy.material_override = Look.tree_material(false)
			proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			_place(proxy, lod, box)
		_:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _place(mi: MultiMeshInstance3D, lod: int, box: AABB) -> void:
	var r := TreeLodPlan.range_m(lod)
	mi.visibility_range_begin = r.x
	mi.visibility_range_end = r.y
	mi.custom_aabb = box
	add_child(mi)


## Writes one instance: yaw about Y, scale (x/z, y), position; then the instance color.
static func _put(buf: PackedFloat32Array, i: int, pos: Vector3, yaw: float, scale: Vector2, color: Color) -> void:
	var c := cos(yaw)
	var s := sin(yaw)
	var o := i * 16
	# row-major 3x4 transform
	buf[o] = c * scale.x
	buf[o + 1] = 0.0
	buf[o + 2] = s * scale.x
	buf[o + 3] = pos.x
	buf[o + 4] = 0.0
	buf[o + 5] = scale.y
	buf[o + 6] = 0.0
	buf[o + 7] = pos.y
	buf[o + 8] = -s * scale.x
	buf[o + 9] = 0.0
	buf[o + 10] = c * scale.x
	buf[o + 11] = pos.z
	buf[o + 12] = color.r
	buf[o + 13] = color.g
	buf[o + 14] = color.b
	buf[o + 15] = 1.0
