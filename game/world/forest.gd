class_name Forest
extends Node3D
## The trees: exactly the real ones in the place's trees.json (TreeList: lidar-measured tops and
## inventory street trees), each at its own position, height and crown width. None is added,
## moved or thinned. Each tree gets the size variant of its kind that needs the least stretch
## (TreeModels.variant_for) and is scaled to its measured size (TreeModels.instance_scale: across by
## crown / model crown, up by height / model height). Drawn with MultiMesh at three levels of detail
## (TreeLodPlan): per 125 m tile and (kind, variant, shape) a full outlined model near (the shape
## comes from the tree's position, TreeModels.shape_for, so a row of street trees is not one tree
## repeated); per tile and kind a cheap one in the middle distance (a variant with few trees in the
## tile is drawn with the kind's commonest variant there, still at its own size), which also casts
## the near trees' shadow; and per 250 m tile and kind one far crown. Lifted with the exaggeration
## in the shader, never stretched.

## Tiles this close to the start are meshed before the ride begins; the others after, within a frame budget.
const FIRST_RADIUS_M := 700.0
const FRAME_BUDGET_US := 6000
const MAX_EXAGGERATION := 1.5  # top of the terrain_exaggeration slider
const SINK_M := 0.25  # trunks start a little below the ground so slopes never show a gap
const MID_MIN_GROUP := 24  # fewer trees than this of one variant in a tile join the kind's largest group there

var count := 0
var _hf: HeightField
var _trees: TreeList
var _queue: Array[Dictionary] = []  # tile layers not yet meshed, nearest the start first


## The game model for a data kind name; a kind the models do not have falls back to the street tree.
static func model_kind(name: String) -> int:
	return TreeModels.Kind.get(name.to_upper(), TreeModels.Kind.STREET)


## Trees within FIRST_RADIUS_M of `start` get their meshes now; the rest are queued for finish().
func build(hf: HeightField, trees: TreeList, start: Vector2) -> void:
	setup(hf, trees, plan(trees, start))
	while not _queue.is_empty() and _queue[0].d <= FIRST_RADIUS_M:
		_run(_queue.pop_front())


## The layers to mesh for these trees, nearest `start` first. Pure data, so a worker thread may plan.
static func plan(trees: TreeList, start: Vector2) -> Array[Dictionary]:
	var near_shapes := {}  # [Vector4i(tile x, tile y, kind, variant), shape] -> tree indices
	var near_tiles := {}  # Vector4i(tile x, tile y, kind, variant) -> tree indices, all shapes
	var far_tiles := {}
	for i in trees.size():
		var p := trees.position(i)
		var kind := model_kind(trees.kind_name(i))
		var variant := TreeModels.variant_for(kind, trees.height_m[i], trees.crown_m[i])
		var near_key := TreeLodPlan.tile_key(p, TreeLodPlan.NEAR_TILE_M)
		var far_key := TreeLodPlan.tile_key(p, TreeLodPlan.FAR_TILE_M)
		var k := Vector4i(near_key.x, near_key.y, kind, variant)
		_bucket(near_shapes, [k, TreeModels.shape_for(kind, p)], i)
		_bucket(near_tiles, k, i)
		_bucket(far_tiles, Vector4i(far_key.x, far_key.y, kind, TreeModels.DEFAULT_VARIANT[kind]), i)
	var jobs: Array[Dictionary] = []
	for ks: Array in near_shapes:
		jobs.append(_job(ks[0], ks[1], TreeLodPlan.Lod.NEAR, near_shapes[ks], start))
	var mid := mid_groups(near_tiles)
	for k: Vector4i in mid:
		jobs.append(_job(k, 0, TreeLodPlan.Lod.MID, mid[k], start))
	for k: Vector4i in far_tiles:
		jobs.append(_job(k, 0, TreeLodPlan.Lod.FAR, far_tiles[k], start))
	jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.d < b.d)
	return jobs


## Takes the trees, the ground under them and the planned layers, without meshing any yet.
func setup(hf: HeightField, trees: TreeList, jobs: Array[Dictionary]) -> void:
	_hf = hf
	_trees = trees
	count = trees.size()
	_queue = jobs


## Meshes the next planned layer; false once there are none left.
func run_next() -> bool:
	if _queue.is_empty():
		return false
	_run(_queue.pop_front())
	return true


## Meshes the queued tiles, nearest first, a few milliseconds of work per frame.
func finish() -> void:
	while not _queue.is_empty():
		var t0 := Time.get_ticks_usec()
		while not _queue.is_empty() and Time.get_ticks_usec() - t0 < FRAME_BUDGET_US:
			_run(_queue.pop_front())
		await get_tree().process_frame


## One layer to mesh: key (tile x, tile y, kind, variant), shape, level of detail, trees, and its
## tile's distance from the start.
static func _job(k: Vector4i, shape: int, lod: int, idx: Array, start: Vector2) -> Dictionary:
	var center := TreeLodPlan.tile_center(Vector2i(k.x, k.y), TreeLodPlan.tile_m(lod))
	return {"k": k, "shape": shape, "lod": lod, "trees": idx, "d": center.distance_to(start)}


func _run(job: Dictionary) -> void:
	var k: Vector4i = job.k
	_add_layer(Vector2i(k.x, k.y), job.lod, job.trees, k.z, k.w, job.shape)


## Middle-distance layers from the near ones (keys: tile x, tile y, kind, variant): within a tile, a
## variant group smaller than MID_MIN_GROUP joins the largest group of its kind.
static func mid_groups(near: Dictionary) -> Dictionary:
	var largest := {}  # Vector3i(tile x, tile y, kind) -> key of its largest group
	for k: Vector4i in near:
		var tk := Vector3i(k.x, k.y, k.z)
		if not largest.has(tk) or near[k].size() > near[largest[tk]].size():
			largest[tk] = k
	var out := {}
	for k: Vector4i in near:
		var into: Vector4i = k if near[k].size() >= MID_MIN_GROUP else largest[Vector3i(k.x, k.y, k.z)]
		if not out.has(into):
			out[into] = []
		out[into].append_array(near[k])
	return out


static func _bucket(into: Dictionary, key: Variant, item: Variant) -> void:
	if not into.has(key):
		into[key] = []
	into[key].append(item)


## One MultiMesh: the tree indices of one kind, size variant and shape at one level of detail.
func _add_layer(key: Vector2i, lod: int, idx: Array, kind: int, variant: int, shape: int) -> void:
	var far := lod == TreeLodPlan.Lod.FAR
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = TreeModels.far_mesh_for(kind, variant) if far else TreeModels.variant_mesh(kind, variant, lod, shape)
	mm.instance_count = idx.size()
	var buf := PackedFloat32Array()
	buf.resize(idx.size() * 16)
	var y_lo := INF
	var y_hi := -INF
	var reach := 0.0
	var tallest := 0.0
	for n in idx.size():
		var i: int = idx[n]
		var p := _trees.position(i)
		var h := _trees.height_m[i]
		var c := _trees.crown_m[i]
		var y: float = _hf.height_at(p.x, p.y) - SINK_M
		y_lo = minf(y_lo, y)
		y_hi = maxf(y_hi, y)
		tallest = maxf(tallest, h)
		reach = maxf(reach, c * 0.5)
		var r := fposmod(p.x * 0.6180339 + p.y * 0.3819660, 1.0)  # stable per-tree yaw and tint
		var tint: float = 0.9 + 0.18 * fposmod(r * 13.7, 1.0)
		var color := Color(tint, tint * (0.96 + 0.08 * fposmod(r * 3.3, 1.0)), tint * 0.97)
		var scale := TreeModels.far_scale_for(kind, h, c) if far else TreeModels.instance_scale(kind, variant, h, c)
		if far:
			color = TreeModels.far_color(kind) * color
		_put(buf, n, Vector3(p.x, y, p.y), r * TAU, scale, color)
	mm.buffer = buf
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.name = "Trees_%d_%d_%s_k%d_v%d_s%d" % [key.x, key.y, TreeLodPlan.Lod.keys()[lod], kind, variant, shape]
	mi.material_override = Look.tree_material(lod == TreeLodPlan.Lod.NEAR)
	var size := TreeLodPlan.tile_m(lod)
	var pad := reach + 1.0  # crowns reach past their tile
	var lift := maxf(y_hi, 0.0) * (MAX_EXAGGERATION - 1.0)
	var box := AABB(Vector3(key.x * size - pad, y_lo - 5.0, key.y * size - pad), Vector3(size + 2.0 * pad, y_hi - y_lo + 5.0 + tallest + lift, size + 2.0 * pad))
	_place(mi, lod, box)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if lod == TreeLodPlan.Lod.MID:
		# near trees cast their shadow from the cheap model (the toon bands hide the difference):
		# the mid layer again, shadow only, over the near range; one for all of a tile's shapes
		var proxy := MultiMeshInstance3D.new()
		proxy.multimesh = mm
		proxy.name = mi.name + "_shadow"
		proxy.material_override = Look.tree_material(false)
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_place(proxy, TreeLodPlan.Lod.NEAR, box)


func _place(mi: MultiMeshInstance3D, lod: int, box: AABB) -> void:
	var r := TreeLodPlan.range_m(lod)
	mi.visibility_range_begin = r.x
	mi.visibility_range_end = r.y
	mi.custom_aabb = box
	add_child(mi)


## Writes one instance: yaw about Y, scale (across, up), position; then the instance color.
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
