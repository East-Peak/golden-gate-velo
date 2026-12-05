class_name Forest
extends Node3D
## The trees: dense Monterey cypress, pine and blue gum in the wood areas, sparse specimen trees
## and shrubs on grass, rows along some streets. Scattered deterministically per tile, none near
## a road or inside a building; drawn with MultiMesh (a detailed outlined model near, a single
## blob far) and lifted with the exaggeration in the shader, never stretched.

const TILE_M := 125.0
const WOOD_SPACING_M := 5.2
const GRASS_SPACING_M := 17.0
const NEAR_END_M := 230.0
const FAR_END_M := 1300.0
const ROAD_CLEAR_M := 3.5
const STREET_ROW_EVERY_M := 15.0
const STREET_KINDS := ["residential", "tertiary", "living_street", "unclassified"]
const SEED := 4242

var count := 0


func build(hf: HeightField, road_mask: RoadMask, ground: GroundMask, groves: GroveMask, footprints: FootprintMask, roads: Array) -> void:
	var bounds := Rect2(hf.x0, hf.z0, (hf.cols - 1) * hf.spacing, (hf.rows - 1) * hf.spacing)
	var blocked := func(x: float, z: float) -> bool:
		return road_mask.edge_distance_at(x, z) < ROAD_CLEAR_M or footprints.covers(x, z) or hf.height_at(x, z) < 0.6
	var wood_density := func(x: float, z: float) -> float:
		var open_ground := ground.value_at(x, z, 1) == 0 and ground.value_at(x, z, 2) == 0 and ground.value_at(x, z, 3) == 0
		var implied := float(groves.value_at(x, z)) / 255.0 if open_ground and not BuildingBatch.is_city(x, z) else 0.0
		return 0.92 * maxf(float(ground.value_at(x, z, 0)) / 255.0, implied)
	var grass_density := func(x: float, z: float) -> float:
		var wood := maxi(ground.value_at(x, z, 0), groves.value_at(x, z))
		var sand := ground.value_at(x, z, 1)
		var lot := ground.value_at(x, z, 2)
		if wood > 0 or sand > 0 or lot > 0:
			return 0.0
		return 0.30 if ground.value_at(x, z, 3) == 0 else 0.12
	var per_tile := {}  # Vector2i -> Array[Vector3(x, z, hash)] with kind encoded by caller
	var tx0 := floori(bounds.position.x / TILE_M)
	var tz0 := floori(bounds.position.y / TILE_M)
	var tx1 := floori(bounds.end.x / TILE_M)
	var tz1 := floori(bounds.end.y / TILE_M)
	for tz in range(tz0, tz1 + 1):
		for tx in range(tx0, tx1 + 1):
			var rect := Rect2(tx * TILE_M, tz * TILE_M, TILE_M, TILE_M).intersection(bounds)
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			var list: Array[Dictionary] = []
			for p in TreeScatter.scatter(rect, SEED, WOOD_SPACING_M, wood_density, blocked):
				list.append({"x": p.x, "z": p.y, "kind": _forest_kind(p.x, p.y, p.z), "r": p.z, "s": 0.78 + 0.5 * fposmod(p.z * 7.3, 1.0)})
			for p in TreeScatter.scatter(rect, SEED + 1, GRASS_SPACING_M, grass_density, blocked):
				var shrub := p.z > 0.55
				list.append({"x": p.x, "z": p.y, "kind": TreeModels.Kind.SHRUB if shrub else (TreeModels.Kind.CYPRESS if p.z < 0.25 else TreeModels.Kind.STREET), "r": p.z, "s": 0.8 + 0.5 * fposmod(p.z * 5.1, 1.0)})
			per_tile[Vector2i(tx, tz)] = list
	for road in roads:
		if not STREET_KINDS.has(road.kind) or road.id.hash() % 3 != 0:
			continue
		var line := PackedVector2Array()
		for p in road.points:
			line.append(Vector2(p[0], p[2]))
		var offset := float(road.width_m) * 0.5 + 3.0
		for p in TreeScatter.along(line, STREET_ROW_EVERY_M, offset, blocked):
			var key := Vector2i(floori(p.x / TILE_M), floori(p.y / TILE_M))
			if per_tile.has(key):
				per_tile[key].append({"x": p.x, "z": p.y, "kind": TreeModels.Kind.STREET, "r": p.z, "s": 0.85 + 0.35 * p.z})
	for key in per_tile:
		_add_tile(key, per_tile[key], hf)


func _forest_kind(x: float, z: float, r: float) -> int:
	var patch := fposmod(float(floori(x / 95.0) * 7919 + floori(z / 95.0) * 104729) * 0.0173, 1.0)
	var gum_share := 0.55 if patch > 0.72 else 0.12
	var pine_share := 0.30 if patch < 0.35 else 0.12
	if r < gum_share:
		return TreeModels.Kind.EUCALYPTUS
	if r < gum_share + pine_share:
		return TreeModels.Kind.PINE
	return TreeModels.Kind.CYPRESS


func _add_tile(key: Vector2i, list: Array, hf: HeightField) -> void:
	if list.is_empty():
		return
	var by_kind := {}
	for t in list:
		if not by_kind.has(t.kind):
			by_kind[t.kind] = []
		by_kind[t.kind].append(t)
	var center := Vector3((key.x + 0.5) * TILE_M, hf.height_at((key.x + 0.5) * TILE_M, (key.y + 0.5) * TILE_M), (key.y + 0.5) * TILE_M)
	for kind in by_kind:
		var trees: Array = by_kind[kind]
		for far in [false, true]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = TreeModels.mesh(kind, far)
			mm.instance_count = trees.size()
			var buf := PackedFloat32Array()
			buf.resize(trees.size() * 16)
			for i in trees.size():
				var t: Dictionary = trees[i]
				var yaw: float = t.r * 97.0
				var sc: float = t.s
				var c := cos(yaw) * sc
				var s := sin(yaw) * sc
				var y: float = hf.height_at(t.x, t.z) - 0.25
				var tint: float = 0.86 + 0.26 * fposmod(t.r * 13.7, 1.0)
				var o := i * 16
				# row-major 3x4 transform: yaw about Y, uniform scale, position
				buf[o] = c
				buf[o + 1] = 0.0
				buf[o + 2] = s
				buf[o + 3] = t.x
				buf[o + 4] = 0.0
				buf[o + 5] = sc
				buf[o + 6] = 0.0
				buf[o + 7] = y
				buf[o + 8] = -s
				buf[o + 9] = 0.0
				buf[o + 10] = c
				buf[o + 11] = t.z
				buf[o + 12] = tint
				buf[o + 13] = tint * (0.96 + 0.08 * fposmod(t.r * 3.3, 1.0))
				buf[o + 14] = tint * 0.97
				buf[o + 15] = 1.0
			mm.buffer = buf
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.name = "Trees_%d_%d_k%d%s" % [key.x, key.y, kind, "_far" if far else ""]
			mi.material_override = Look.vertex_color_material(Look.EXAG_INSTANCE, not far, true)
			mi.extra_cull_margin = 90.0
			mi.visibility_range_begin = NEAR_END_M if far else 0.0
			mi.visibility_range_end = FAR_END_M if far else NEAR_END_M
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if far else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.custom_aabb = AABB(Vector3(key.x * TILE_M, -10.0, key.y * TILE_M), Vector3(TILE_M, 220.0, TILE_M))
			add_child(mi)
			if not far:
				count += trees.size()
