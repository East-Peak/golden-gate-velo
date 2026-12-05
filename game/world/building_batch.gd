class_name BuildingBatch
extends Node3D
## Every building, batched into a few meshes per 250 m tile (walls and roofs, each with an outline
## hull). Buildings within reach of a road also get a wall collider: one concave shape per
## building, positioned with the world's visual_y() so it follows the exaggeration slider.

const TILE_M := 250.0
const COLLIDE_WITHIN_M := 40.0
const VISIBLE_M := 1500.0
const CULL_MARGIN_M := 90.0
const SKIRT_MIN_M := 3.0
## The city past the Presidio wall: restrained San Francisco pastels, mostly off-whites.
const CITY_PASTELS := [
	Color(0.82, 0.86, 0.87), Color(0.91, 0.83, 0.75), Color(0.86, 0.88, 0.80), Color(0.92, 0.89, 0.78),
	Color(0.87, 0.80, 0.82), Color(0.82, 0.82, 0.86), Color(0.92, 0.92, 0.90), Color(0.92, 0.91, 0.86),
]
const CITY_ROOFS := [Color(0.38, 0.36, 0.36), Color(0.46, 0.40, 0.36), Color(0.32, 0.34, 0.37)]
## Presidio: cream stucco and white clapboard, with the red-brick barracks of the Main Post.
const PRESIDIO_WALLS := [
	Color(0.91, 0.87, 0.77), Color(0.91, 0.87, 0.77), Color(0.89, 0.84, 0.73), Color(0.93, 0.92, 0.88),
	Color(0.93, 0.92, 0.88), Color(0.58, 0.28, 0.22), Color(0.62, 0.31, 0.24), Color(0.87, 0.80, 0.68),
]
const PRESIDIO_ROOFS := [
	Color(0.66, 0.29, 0.19), Color(0.62, 0.27, 0.18), Color(0.70, 0.33, 0.21), Color(0.36, 0.38, 0.41),
]
const FLAT_ROOF := Color(0.46, 0.45, 0.44)

var _bodies: Array[Dictionary] = []  # {node, base_y}


## list: buildings.json. The route supplies road distances for colliders, hf the ground under each footprint.
func build(list: Array, route: Route, hf: HeightField, bounds: Rect2) -> void:
	var tiles := {}  # key -> BuildingGeometry accumulating that tile
	for b in list:
		var center := _centroid(b.footprint)
		var key := Vector2i(floori(center.x / TILE_M), floori(center.y / TILE_M))
		if not tiles.has(key):
			tiles[key] = {"geo": BuildingGeometry.new(), "bodies": []}
		var palette_wall := _wall_color(b, center)
		var palette_roof := _roof_color(b, center)
		var geo := BuildingGeometry.new()
		var skirt := maxf(SKIRT_MIN_M, float(b.base_y) - _lowest_ground(b.footprint, hf) + 1.5)
		geo.add(b.footprint, float(b.height_m), float(b.base_y), skirt, palette_wall, palette_roof, _roof_kind(b, center))
		var tile: Dictionary = tiles[key]
		_merge(tile.geo, geo)
		if not geo.wall_faces.is_empty():
			var near := route.nearest_road(center.x, center.y, COLLIDE_WITHIN_M + _radius(b.footprint, center))
			if near != null:
				_add_collider(geo, float(b.base_y), str(b.id))
	for key in tiles:
		var geo: BuildingGeometry = tiles[key].geo
		var mesh := ArrayMesh.new()
		geo.walls.add_to(mesh)
		var wall_surfaces := mesh.get_surface_count()
		geo.roofs.add_to(mesh)
		var mi := MeshInstance3D.new()
		mi.name = "Tile_%d_%d" % [key.x, key.y]
		mi.mesh = mesh
		mi.set_surface_override_material(0, Look.wall_material())
		if mesh.get_surface_count() > wall_surfaces:
			mi.set_surface_override_material(wall_surfaces, Look.vertex_color_material(Look.EXAG_VERTEX, true, true))
		mi.extra_cull_margin = CULL_MARGIN_M
		mi.visibility_range_end = VISIBLE_M
		add_child(mi)


func apply_exaggeration(e: float) -> void:
	for b in _bodies:
		b.node.position.y = b.base_y * e


func _add_collider(geo: BuildingGeometry, base_y: float, id: String) -> void:
	var body := StaticBody3D.new()
	body.name = "B" + id
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(geo.wall_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	_bodies.append({"node": body, "base_y": base_y})


## Appends one building's triangles to the tile's accumulating surfaces.
func _merge(into: BuildingGeometry, one: BuildingGeometry) -> void:
	for pair in [[into.walls, one.walls], [into.roofs, one.roofs]]:
		var dst: BuildingGeometry._Surface = pair[0]
		var src: BuildingGeometry._Surface = pair[1]
		dst.verts.append_array(src.verts)
		dst.normals.append_array(src.normals)
		dst.colors.append_array(src.colors)
		dst.uvs.append_array(src.uvs)
		dst.uv2s.append_array(src.uv2s)
		dst.smooth.append_array(src.smooth)


static func is_city(x: float, z: float) -> bool:
	return x > 1330.0 or z > 880.0 or (x < -1600.0 and z > 900.0)


static func _pick(list: Array, h: float) -> Color:
	return list[int(h * 9973.0) % list.size()]


static func _hash(id: String, salt: float) -> float:
	return fposmod(float(id.hash() % 100000) * 0.61803 + salt, 1.0)


static func _wall_color(b: Dictionary, c: Vector2) -> Color:
	var h := _hash(str(b.id), 0.0)
	var base: Color = _pick(CITY_PASTELS if is_city(c.x, c.y) else PRESIDIO_WALLS, h)
	if str(b.kind) == "bunker":
		base = Color(0.55, 0.54, 0.52)
	var v := 0.93 + 0.12 * _hash(str(b.id), 0.37)
	return Color(base.r * v, base.g * v, base.b * v)


static func _roof_color(b: Dictionary, c: Vector2) -> Color:
	var h := _hash(str(b.id), 0.5)
	var base: Color = _pick(CITY_ROOFS if is_city(c.x, c.y) else PRESIDIO_ROOFS, h)
	var v := 0.92 + 0.14 * _hash(str(b.id), 0.11)
	return Color(base.r * v, base.g * v, base.b * v)


## City blocks are mostly flat or gabled by size; the Presidio gets pitched roofs where the shape allows.
static func _roof_kind(b: Dictionary, c: Vector2) -> String:
	if str(b.kind) == "bunker":
		return "flat"
	return "auto"


static func _centroid(fp: Array) -> Vector2:
	var c := Vector2.ZERO
	for p in fp:
		c += Vector2(p[0], p[1])
	return c / fp.size()


static func _radius(fp: Array, c: Vector2) -> float:
	var r := 0.0
	for p in fp:
		r = maxf(r, c.distance_to(Vector2(p[0], p[1])))
	return r


static func _lowest_ground(fp: Array, hf: HeightField) -> float:
	var lo := INF
	for p in fp:
		lo = minf(lo, hf.height_at(p[0], p[1]))
	return lo
