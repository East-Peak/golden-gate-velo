class_name FacadeBlock
extends Node3D
## Rule-dressed buildings for a place: every building's street walls found from the roads, dressed by
## its FacadeStyle description, batched into one near mesh (full relief) and one far mesh (boxes with
## painted windows) per TILE_M tile, switched by distance. Each mesh is one surface plus its outline.

const TILE_M := 250.0
const SKIRT_MIN_M := 3.0
const ROAD_SEARCH_M := 40.0
const NOT_A_STREET := ["footway", "path", "cycleway", "steps", "track", "bridleway"]

## Counted while building: buildings, focus buildings, triangles near and far, and for the focus
## buildings (the block itself) their triangles and how many had year and stories from data.
var stats := {"buildings": 0, "focus": 0, "near_tris": 0, "far_tris": 0, "focus_near_tris": 0, "focus_far_tris": 0,
	"focus_year_data": 0, "focus_stories_data": 0, "meshes": 0, "build_ms": 0}
var descriptions := {}  # building id -> its facade description (for the review numbers)
var fronts := PackedVector2Array()  # the middle of every street wall (for the sidewalk's building line)
var garages: Array = []             # every dressed garage door, [end, end] (for driveway cuts)


func build(list: Array, route: Route, hf: HeightField, detail_view_m: float) -> void:
	var t0 := Time.get_ticks_msec()
	var kinds := {}
	for r in route.roads:
		kinds[str(r.id)] = str(r.kind)
	var road_dist := func(p: Vector2) -> float:
		var hit := route.nearest_road(p.x, p.y, ROAD_SEARCH_M)
		if hit == null or NOT_A_STREET.has(kinds.get(hit.road_id, "")):
			return INF
		return hit.dist - hit.half_width
	var tiles := {}  # key -> [near geometry, far geometry]
	for b: Dictionary in list:
		var pts := PackedVector2Array()
		for p in b.footprint:
			pts.append(Vector2(p[0], p[1]))
		if pts.size() < 3:
			continue
		var c := Vector2.ZERO
		for p in pts:
			c += p
		c /= pts.size()
		var key := Vector2i(floori(c.x / TILE_M), floori(c.y / TILE_M))
		if not tiles.has(key):
			tiles[key] = [FacadeGeometry.new(), FacadeGeometry.new()]
		var street := FacadeWalls.street_edges(pts, road_dist)
		var frontage := 0.0
		for i in street:
			frontage = maxf(frontage, pts[i].distance_to(pts[(i + 1) % pts.size()]))
		for i in street:
			fronts.append((pts[i] + pts[(i + 1) % pts.size()]) * 0.5)
		var d := FacadeStyle.describe(b, frontage)
		descriptions[str(b.id)] = d
		if FacadeStyle.all_sides(d):
			street = PackedInt32Array(range(pts.size()))
		var base := float(b.base_y)
		var lowest := INF
		for p in pts:
			lowest = minf(lowest, hf.height_at(p.x, p.y))
		var skirt := maxf(SKIRT_MIN_M, base - lowest + 1.5)
		var ground_at := func(p: Vector2) -> float: return hf.height_at(p.x, p.y) - base
		var near: FacadeGeometry = tiles[key][0]
		var far: FacadeGeometry = tiles[key][1]
		var n0 := near.triangle_count()
		var f0 := far.triangle_count()
		near.add(pts, float(b.height_m), base, skirt, street, d, ground_at, true)
		far.add(pts, float(b.height_m), base, skirt, street, d, ground_at, false)
		stats.buildings += 1
		if b.get("focus", false):
			stats.focus += 1
			stats.focus_near_tris += near.triangle_count() - n0
			stats.focus_far_tris += far.triangle_count() - f0
			stats.focus_year_data += 1 if d.year_from_data else 0
			stats.focus_stories_data += 1 if d.stories_from_data else 0
	for key: Vector2i in tiles:
		garages.append_array(tiles[key][0].garages)
		_add_mesh(tiles[key][0], 0.0, detail_view_m, "Near_%d_%d" % [key.x, key.y])
		_add_mesh(tiles[key][1], detail_view_m, 0.0, "Far_%d_%d" % [key.x, key.y])
		stats.near_tris += tiles[key][0].triangle_count()
		stats.far_tris += tiles[key][1].triangle_count()
	stats.build_ms = Time.get_ticks_msec() - t0


func _add_mesh(geo: FacadeGeometry, begin: float, end: float, name_: String) -> void:
	var mesh := ArrayMesh.new()
	geo.add_to(mesh)
	if mesh.get_surface_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = name_
	mi.mesh = mesh
	mi.material_override = material()
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	mi.extra_cull_margin = 90.0
	add_child(mi)
	stats.meshes += 1


static var _material: Material


## The facade shader with the world's outline hull, which leaves the relief details unoutlined.
static func material() -> Material:
	if _material == null:
		var m := ShaderMaterial.new()
		m.shader = Look.shader("facade")
		var hull: Material = Look.hull(true, Look.EXAG_VERTEX).duplicate()
		hull.set_shader_parameter("skip_foliage", true)
		m.next_pass = hull
		_material = m
	return _material
