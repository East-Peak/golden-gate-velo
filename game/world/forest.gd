class_name Forest
extends Node3D
## The trees: exactly the real ones in the place's trees.json (TreeList: lidar-measured tops and
## inventory street trees), each at its own position, height and crown width. None is added,
## moved or thinned. Drawn with MultiMesh at three levels of detail (TreeLodPlan): per 125 m tile
## and kind a full outlined model near and a cheap one in the middle distance, and per 250 m tile
## one shared far crown for every kind. Each instance is scaled from its model's own size to the
## real tree (TreeList.instance_scale): across by crown / model crown width, up by height / model
## height. Lifted with the exaggeration in the shader, never stretched.

## Tiles this close to the start are meshed before the ride begins; the others after, within a frame budget.
const FIRST_RADIUS_M := 700.0
const FRAME_BUDGET_US := 6000
const MAX_EXAGGERATION := 1.5  # top of the terrain_exaggeration slider
const SINK_M := 0.25  # trunks start a little below the ground so slopes never show a gap

var count := 0
var _hf: HeightField
var _trees: TreeList
var _queue: Array[Dictionary] = []  # tile layers not yet meshed, nearest the start first
static var _nominal := {}


## The game model for a data kind name; a kind the models do not have yet falls back to the street tree.
static func model_kind(name: String) -> int:
	return TreeModels.Kind.get(name.to_upper(), TreeModels.Kind.STREET)


## (crown width, height) of a kind's model at a level of detail, read from the mesh itself.
static func nominal_size(kind: int, lod: int) -> Vector2:
	var key := kind * 3 + lod
	if not _nominal.has(key):
		var box := TreeModels.mesh(kind, lod).get_aabb()
		_nominal[key] = Vector2(maxf(box.size.x, box.size.z), box.end.y)
	return _nominal[key]


## Trees within FIRST_RADIUS_M of `start` get their meshes now; the rest are queued for finish().
func build(hf: HeightField, trees: TreeList, start: Vector2) -> void:
	_hf = hf
	_trees = trees
	count = trees.size()
	var near_tiles := {}
	var far_tiles := {}
	for i in trees.size():
		var p := trees.position(i)
		_bucket(near_tiles, TreeLodPlan.tile_key(p, TreeLodPlan.NEAR_TILE_M), i)
		_bucket(far_tiles, TreeLodPlan.tile_key(p, TreeLodPlan.FAR_TILE_M), i)
	var jobs: Array[Dictionary] = []
	for key in near_tiles:
		var by_kind := {}
		for i in near_tiles[key]:
			_bucket(by_kind, model_kind(trees.kind_name(i)), i)
		var center := TreeLodPlan.tile_center(key, TreeLodPlan.NEAR_TILE_M)
		for kind in by_kind:
			for lod in [TreeLodPlan.Lod.NEAR, TreeLodPlan.Lod.MID]:
				jobs.append({"key": key, "lod": lod, "trees": by_kind[kind], "kind": kind, "d": center.distance_to(start)})
	for key in far_tiles:
		var center := TreeLodPlan.tile_center(key, TreeLodPlan.FAR_TILE_M)
		jobs.append({"key": key, "lod": TreeLodPlan.Lod.FAR, "trees": far_tiles[key], "kind": -1, "d": center.distance_to(start)})
	jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.d < b.d)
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
	_add_layer(job.key, job.lod, job.trees, job.kind)


static func _bucket(into: Dictionary, key: Variant, item: Variant) -> void:
	if not into.has(key):
		into[key] = []
	into[key].append(item)


## One MultiMesh: tree indices of one kind at NEAR or MID, or of every kind (kind -1) at FAR.
func _add_layer(key: Vector2i, lod: int, idx: Array, kind: int) -> void:
	var far := lod == TreeLodPlan.Lod.FAR
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = TreeModels.far_mesh() if far else TreeModels.mesh(kind, lod)
	mm.instance_count = idx.size()
	var buf := PackedFloat32Array()
	buf.resize(idx.size() * 16)
	var y_lo := INF
	var y_hi := -INF
	var tallest := 0.0
	for n in idx.size():
		var i: int = idx[n]
		var p := _trees.position(i)
		var y: float = _hf.height_at(p.x, p.y) - SINK_M
		y_lo = minf(y_lo, y)
		y_hi = maxf(y_hi, y)
		tallest = maxf(tallest, _trees.height_m[i])
		var r := fposmod(p.x * 0.6180339 + p.y * 0.3819660, 1.0)  # stable per-tree yaw and tint
		var tint: float = 0.9 + 0.18 * fposmod(r * 13.7, 1.0)
		var color := Color(tint, tint * (0.96 + 0.08 * fposmod(r * 3.3, 1.0)), tint * 0.97)
		var tree_kind := model_kind(_trees.kind_name(i))
		var nominal := Vector2.ONE if far else nominal_size(kind, lod)
		var scale := TreeList.instance_scale(_trees.height_m[i], _trees.crown_m[i], nominal)
		if far:
			color = TreeModels.far_color(tree_kind) * color
		_put(buf, n, Vector3(p.x, y, p.y), r * TAU, scale, color)
	mm.buffer = buf
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.name = "Trees_%d_%d_%s%s" % [key.x, key.y, TreeLodPlan.Lod.keys()[lod], "" if far else "_k%d" % kind]
	mi.material_override = Look.tree_material(lod == TreeLodPlan.Lod.NEAR)
	var size := TreeLodPlan.tile_m(lod)
	var pad := 30.0  # the widest crowns reach past their tile
	var lift := maxf(y_hi, 0.0) * (MAX_EXAGGERATION - 1.0)
	var box := AABB(Vector3(key.x * size - pad, y_lo - 5.0, key.y * size - pad), Vector3(size + 2.0 * pad, y_hi - y_lo + 5.0 + tallest + lift, size + 2.0 * pad))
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
