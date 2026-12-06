class_name FacadeDriver
extends Node
## --facades=<dir> with --place=facades/<block> (windowed): the facade test's review pictures, in the
## game's own light, sky, haze and post. The plain boxes are swapped for the rule-dressed ones and
## each shot is taken both ways:
##   <block>_<view>_after/_before.png   each reference photo's position and heading, eye 1.5 m
##   <block>_curb_<side>_after/_before  from one curb looking across at the other side's street wall
##   <block>_oblique_after/_before      the block from above at an angle
## Writes <block>_numbers.json (building counts, data versus inferred, triangles, draw calls, build
## time) and quits. Run with scripts/facades.

const EYE_M := 1.5
const SETTLE_FRAMES := 12
const CURB_M := 6.0           # the far curb's distance from the street's center line
const CURB_ACROSS_DEG := 62.0 # a curb view looks this far off the street's direction, across it
const OBLIQUE_BACK_M := 95.0
const OBLIQUE_UP_M := 55.0
const SIDEWALK_STEP_M := 4.0
const OBLIQUE_CLEAR_M := 30.0  # the overview camera stays this far above the place's tallest building

var _ride: Node
var _dir: String
var _facades: FacadeBlock
var _plain: MeshInstance3D


func configured(ride: Node, dir: String) -> FacadeDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	run.call_deferred()
	return self


func run() -> void:
	var w: WorldBuilder = _ride.world
	_ride.bike.enabled = false
	_ride.bike.visible = false
	_ride.hud.visible = false
	var info: Dictionary = w.meta.facades
	var key: String = info.key
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(w.data_dir.path_join("buildings.json")))
	_facades = FacadeBlock.new()
	_facades.name = "Facades"
	w.add_child(_facades)
	_facades.build(list, w.route, w.height_field, _ride.tuning.facade_detail_m)
	w.add_child(_sidewalks(w, info))
	w.buildings.visible = false
	_plain = _plain_boxes(list, w.height_field)
	w.add_child(_plain)
	var cam: ChaseCamera = _ride.camera
	var aspect := float(get_viewport().get_visible_rect().size.x) / get_viewport().get_visible_rect().size.y
	var calls := {}
	for v: Dictionary in info.views:
		cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(float(v.hfov)) * 0.5) / aspect))
		var at := Vector2(v.x, v.z)
		var h := deg_to_rad(float(v.heading_deg))
		var fwd := Vector2(sin(h), -cos(h))
		cam.fixed_view = _eye_view(w, at, at + fwd * 60.0)
		calls[v.name] = await _both("%s_%s" % [key, v.name])
	cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(70.0) * 0.5) / aspect))
	var seg: Array = info.segment
	var a := Vector2(seg[0][0], seg[0][1])
	var b := Vector2(seg[1][0], seg[1][1])
	var mid := (a + b) * 0.5
	var along := (b - a).normalized()
	var side := Vector2(-along.y, along.x)
	for s in [1.0, -1.0]:
		var eye: Vector2 = mid + side * CURB_M * s - along * 10.0
		var across := deg_to_rad(CURB_ACROSS_DEG)
		var look: Vector2 = along * cos(across) - side * s * sin(across)
		cam.fixed_view = _eye_view(w, eye, eye + look * 40.0)
		await _both("%s_curb_%s" % [key, "a" if s > 0.0 else "b"])
	var ground := w.visual_y(w.height_field.height_at(mid.x, mid.y))
	var up := maxf(OBLIQUE_UP_M, _tallest(list) + OBLIQUE_CLEAR_M)
	var back := OBLIQUE_BACK_M * up / OBLIQUE_UP_M
	var from := mid - along * back * 0.9 + side * back * 0.35
	cam.fixed_view = Transform3D(Basis.looking_at(Vector3(mid.x, ground + 4.0, mid.y) - Vector3(from.x, ground + up, from.y), Vector3.UP), Vector3(from.x, ground + up, from.y))
	calls["oblique"] = await _both("%s_oblique" % key)
	var numbers := _facades.stats.duplicate()
	numbers.block = info.name
	numbers.draw_calls = calls
	numbers.focus_detail = _focus_details(list)
	var f := FileAccess.open(_dir.path_join("%s_numbers.json" % key), FileAccess.WRITE)
	f.store_string(JSON.stringify(numbers, " "))
	print("FACADES ", key, " ", JSON.stringify(_facades.stats))
	get_tree().quit()


## Shoots the dressed version, then the plain boxes; returns the draw calls of each frame.
func _both(name: String) -> Dictionary:
	var out := {}
	_facades.visible = true
	_plain.visible = false
	out.after = await _shoot(name + "_after.png")
	_facades.visible = false
	_plain.visible = true
	out.before = await _shoot(name + "_before.png")
	_facades.visible = true
	_plain.visible = false
	return out


## The block street's sidewalks (Sidewalk rule, SidewalkMesh), in both the dressed and plain pictures.
func _sidewalks(w: WorldBuilder, info: Dictionary) -> MeshInstance3D:
	var center := PackedVector2Array()
	var dist := 0.0
	while dist <= w.route.length():
		var p := w.route.point_at(dist)
		center.append(Vector2(p.x, p.z))
		dist += SIDEWALK_STEP_M
	var widths: Array[float] = []
	for r: Dictionary in w.route.roads:
		if str(r.get("name", "")) == str(info.street):
			widths.append(float(r.width_m))
	widths.sort()
	var half := widths[widths.size() / 2] * 0.5 if not widths.is_empty() else 3.3
	var lines := Sidewalk.building_lines(center, _facades.fronts, half)
	var plan := Sidewalk.plan(center, half, lines, _facades.garages)
	var hf := w.height_field
	var mi := MeshInstance3D.new()
	mi.name = "Sidewalks"
	mi.mesh = SidewalkMesh.build(plan, center, func(q: Vector2) -> float: return w.visual_y(hf.height_at(q.x, q.y)))
	mi.material_override = Look.vertex_color_material()
	print("SIDEWALKS half_road=%.1f lines=%s sides=%d cuts=%s" % [half, lines, plan.sides.size(), plan.sides.map(func(sd: Dictionary) -> int: return sd.cuts.size())])
	return mi


## BuildingGeometry's vertices are relative to the base, and the city's building shader adds only the
## exaggeration's share of it, so the world draws every building base_y too low (unseen near sea level,
## up to 90 m low in the Richmond). These boxes take the base into their vertices, as FacadeGeometry does.
static func _lift(verts: PackedVector3Array, base_y: float) -> PackedVector3Array:
	for i in verts.size():
		verts[i].y += base_y
	return verts


## The boxes as the city draws them today (BuildingGeometry, the city's pastel walls and roofs); the
## world's own batch is not used because these places sit where the Presidio's colors would apply.
func _plain_boxes(list: Array, hf: HeightField) -> MeshInstance3D:
	var geo := BuildingGeometry.new()
	var city := Vector2(1.0e5, 1.0e5)
	for b: Dictionary in list:
		var one := BuildingGeometry.new()
		var lowest := INF
		for p in b.footprint:
			lowest = minf(lowest, hf.height_at(p[0], p[1]))
		var skirt := maxf(FacadeBlock.SKIRT_MIN_M, float(b.base_y) - lowest + 1.5)
		one.add(b.footprint, float(b.height_m), float(b.base_y), skirt, BuildingBatch._wall_color(b, city), BuildingBatch._roof_color(b, city))
		for surface: BuildingGeometry._Surface in [one.walls, one.roofs]:
			surface.verts = _lift(surface.verts, float(b.base_y))
		for pair in [[geo.walls, one.walls], [geo.roofs, one.roofs]]:
			for field in ["verts", "normals", "colors", "uvs", "uv2s", "smooth"]:
				pair[0].set(field, pair[0].get(field) + pair[1].get(field))
	var mesh := ArrayMesh.new()
	geo.walls.add_to(mesh)
	var walls := mesh.get_surface_count()
	geo.roofs.add_to(mesh)
	var mi := MeshInstance3D.new()
	mi.name = "PlainBoxes"
	mi.mesh = mesh
	mi.set_surface_override_material(0, Look.wall_material())
	if mesh.get_surface_count() > walls:
		mi.set_surface_override_material(walls, Look.vertex_color_material(Look.EXAG_VERTEX, true, true))
	return mi


func _eye_view(w: WorldBuilder, at: Vector2, target: Vector2) -> Transform3D:
	var e := Vector3(at.x, w.visual_y(w.height_field.height_at(at.x, at.y)) + EYE_M, at.y)
	var t := Vector3(target.x, w.visual_y(w.height_field.height_at(target.x, target.y)) + EYE_M, target.y)
	return Transform3D(Basis.looking_at(t - e, Vector3.UP), e)


func _shoot(file: String) -> int:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	get_viewport().get_texture().get_image().save_png(_dir.path_join(file))
	return calls


func _tallest(list: Array) -> float:
	var top := 0.0
	for b: Dictionary in list:
		top = maxf(top, float(b.height_m))
	return top


## Per focus building: its facts and the description's main choices, for numbers.md.
func _focus_details(list: Array) -> Array:
	var out := []
	for b: Dictionary in list:
		if not b.get("focus", false) or not _facades.descriptions.has(str(b.id)):
			continue
		var d: Dictionary = _facades.descriptions[str(b.id)]
		out.append({"id": b.id, "height_m": b.height_m, "year": b.year_built, "stories": b.stories, "use": b.use,
			"era": d.era, "floors": d.floors, "stories_from_data": d.stories_from_data, "ground": d.ground,
			"windows": d.windows, "bay": d.bay, "cornice": d.cornice, "material": d.material})
	return out
