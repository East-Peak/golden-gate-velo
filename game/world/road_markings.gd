class_name RoadMarkings
extends RefCounted
## Lane markings as thin ribbons: a double yellow center on two-way arterials, a dashed yellow
## center on wide streets, white edge lines on the widest roads. Nothing on service roads, paths
## and cycleways. The road itself is painted by the terrain shader; the marking shader pulls these
## toward the camera so they sit on it without z-fighting. Heights are true (the world's Y scale
## stretches them with the ground). Meshes are built per 400 m tile.

const TILE_M := 400.0
const STEP_M := 2.0
const END_TRIM_M := 5.0
const LINE_W := 0.10
const DOUBLE_OFFSET := 0.10  # each line's center from the road center: 10 cm lines, 10 cm apart
const DASH_M := 3.0
const GAP_M := 6.0
const YELLOW := Color(0.84, 0.68, 0.22)  # traffic yellow, sun-faded
const WHITE := Color(0.84, 0.84, 0.81)
const DOUBLE_KINDS := ["secondary", "tertiary"]
const DASH_KINDS := ["residential", "unclassified"]
const DASH_MIN_WIDTH_M := 6.5
const EDGE_KINDS := ["secondary"]


## Returns {tile Vector2i: ArrayMesh}.
static func build(roads: Array, hf: HeightField) -> Dictionary:
	var out := {}
	var arrays := build_arrays(roads, hf)
	for key in arrays:
		out[key] = TerrainChunk.to_mesh(arrays[key])
	return out


## Returns {tile Vector2i: surface arrays} (no resources, so a worker thread may call it). With a
## clip rectangle, only the pieces that start inside it (a tiled place's tile draws its own share
## of each road, measured from the road's own start so dashes line up across tile edges). Bridges
## and tunnels carry no ground paint.
static func build_arrays(roads: Array, hf: HeightField, clip: Rect2 = Rect2()) -> Dictionary:
	var clipped := clip.has_area()
	var tiles := {}
	for road in roads:
		if Route.level_of(road) != "ground":
			continue
		var kind: String = road.kind
		var width := float(road.width_m)
		var style := ""
		if DOUBLE_KINDS.has(kind) and width >= 6.0:
			style = "double"
		elif DASH_KINDS.has(kind) and width >= DASH_MIN_WIDTH_M:
			style = "dash"
		if style == "":
			continue
		var line := resample(road.points, STEP_M)
		if line.size() < 4:
			continue
		var total := (line.size() - 1) * STEP_M
		for i in line.size() - 1:
			var s := i * STEP_M
			if s < END_TRIM_M or s > total - END_TRIM_M:
				continue
			var a := line[i]
			var b := line[i + 1]
			if clipped and not clip.has_point(a):
				continue
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x)
			var key := Vector2i(floori(a.x / TILE_M), floori(a.y / TILE_M))
			if not tiles.has(key):
				tiles[key] = _Strip.new()
			var strip: _Strip = tiles[key]
			if style == "double":
				strip.segment(a, b, side * DOUBLE_OFFSET, LINE_W, YELLOW, hf)
				strip.segment(a, b, -side * DOUBLE_OFFSET, LINE_W, YELLOW, hf)
			elif fposmod(s, DASH_M + GAP_M) < DASH_M:
				strip.segment(a, b, Vector2.ZERO, LINE_W, YELLOW, hf)
			if EDGE_KINDS.has(kind):
				var off := width * 0.5 - 0.45
				strip.segment(a, b, side * off, LINE_W, WHITE, hf)
				strip.segment(a, b, -side * off, LINE_W, WHITE, hf)
	var out := {}
	for key in tiles:
		out[key] = tiles[key].to_arrays()
	return out


## Points [x, y, z] resampled every `step` meters in the x/z plane.
static func resample(points: Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.size() < 2:
		return out
	var carry := 0.0
	out.append(Vector2(points[0][0], points[0][2]))
	for i in points.size() - 1:
		var a := Vector2(points[i][0], points[i][2])
		var b := Vector2(points[i + 1][0], points[i + 1][2])
		var seg := a.distance_to(b)
		var d := step - carry
		while d <= seg:
			out.append(a.lerp(b, d / seg))
			d += step
		carry = seg - (d - step)
	return out


class _Strip:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func segment(a: Vector2, b: Vector2, offset: Vector2, width: float, color: Color, hf: HeightField) -> void:
		var dir := (b - a).normalized()
		var side := Vector2(-dir.y, dir.x) * width * 0.5
		var base := verts.size()
		for p in [a + offset - side, a + offset + side, b + offset - side, b + offset + side]:
			verts.append(Vector3(p.x, hf.height_at(p.x, p.y), p.y))
			colors.append(color)
		# seen from above (z down the screen) this order is clockwise
		indices.append_array([base, base + 1, base + 3, base, base + 3, base + 2])

	func to_arrays() -> Array:
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		normals.fill(Vector3.UP)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays
