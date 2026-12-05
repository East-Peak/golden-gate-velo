class_name TourDriver
extends Node
## Art-director tour: fixed cameras at real viewpoints around the Presidio, one PNG each. Chase
## views drop the (frozen) bike on a real spot and use the game's own camera; free views place a
## camera by eye and target in true meters (heights above the ground, exaggeration applied).
## Run with scripts/shots --tour; the wrapper builds the contact sheet.

const SETTLE_FRAMES := 14

var _ride: Node
var _dir: String
var _views: Array[Dictionary] = []


func configured(ride: Node, dir: String) -> TourDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	run.call_deferred()
	return self


func run() -> void:
	print("TOUR start")
	var bike: BikeController = _ride.bike
	var cam: ChaseCamera = _ride.camera
	bike.enabled = false
	_ride.hud.visible = false
	_views = _make_views()
	var only := str(_ride.args.get("only", ""))
	for i in _views.size():
		var v: Dictionary = _views[i]
		if only != "" and not only.split(",").has(v.name):
			continue
		print("TOUR view ", v.name)
		_apply(v, bike, cam)
		if v.kind == "chase":
			# the camera snaps on respawn to the bike's interpolated pose, which only catches up
			# with a teleport after a physics tick; snap it again once it has
			await get_tree().physics_frame
			await get_tree().physics_frame
			bike.respawned.emit()
		print("TOUR applied")
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [_dir, i, v.name])
		if v.has("stats"):
			_print_stats(v.name)
	print("TOUR saved to ", _dir)
	get_tree().quit()


func _print_stats(label: String) -> void:
	var vp := get_viewport()
	var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	print("STATS %s draw_calls=%d primitives=%d" % [label, calls, prims])


func _apply(v: Dictionary, bike: BikeController, cam: ChaseCamera) -> void:
	cam.fixed_view = null
	bike.visual.debug = {}
	if v.kind == "free":
		var e: Vector3 = v.eye
		var t: Vector3 = v.target
		cam.fixed_view = Transform3D(Basis.looking_at(t - e, Vector3.UP), e)
		return
	_place(v, bike)
	if v.kind == "hero":
		# a close look at bike and rider from an offset in the bike's frame (right, up, back)
		var origin := bike.global_position + Vector3(0, 0.85, 0)
		var b := bike.global_transform.basis
		var off: Vector3 = v.offset
		var eye := origin + b.x * off.x + Vector3.UP * off.y + b.z * off.z
		bike.visual.debug = {"pose": "hoods_cruise", "crank": 0.5, "lean": 0.0}
		cam.fixed_view = Transform3D(Basis.looking_at(origin - eye, Vector3.UP), eye)


## Puts the frozen bike at a drop, a route distance, or partway along a named road.
func _place(v: Dictionary, bike: BikeController) -> void:
	var route: Route = _ride.world.route
	if v.has("drop"):
		bike.teleport_to_drop(v.drop)
	elif v.has("road"):
		var pts := _road_points(v.road)
		var i := clampi(int(pts.size() * float(v.get("nth", 0.5))), 0, pts.size() - 2)
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var heading := atan2(b[0] - a[0], -(b[2] - a[2]))
		bike.place_at(a[0], a[2], heading + (PI if v.get("reverse", false) else 0.0))
	else:
		var s: float = v.dist
		var p: Vector3 = route.point_at(s)
		bike.place_at(p.x, p.z, route.heading_at(s))


## A point `up` meters above the displayed ground at (x, z).
func _at(x: float, z: float, up: float) -> Vector3:
	var w: WorldBuilder = _ride.world
	return Vector3(x, w.visual_y(maxf(w.height_field.height_at(x, z), 0.0)) + up, z)


## The longest piece of a named road, as its [x, y, z] points.
func _road_points(name_part: String) -> Array:
	var best: Array = []
	for road in _ride.world.route.roads:
		if str(road.name).contains(name_part) and road.points.size() > best.size():
			best = road.points
	return best


func _make_views() -> Array[Dictionary]:
	var tower := _at(-1065.0, -1654.0, 120.0)
	var out: Array[Dictionary] = []
	out.append({"kind": "chase", "name": "drop1_flat", "drop": 0, "stats": true})
	out.append({"kind": "chase", "name": "drop2_climb", "drop": 1, "stats": true})
	out.append({"kind": "chase", "name": "drop3_descent", "drop": 2, "stats": true})
	out.append({"kind": "chase", "name": "drop4_corners", "drop": 3, "stats": true})
	out.append({"kind": "chase", "name": "washington_forest", "road": "Washington Boulevard", "nth": 0.45, "stats": true})
	out.append({"kind": "chase", "name": "arguello_corners", "road": "Arguello Boulevard", "nth": 0.8, "stats": true})
	out.append({"kind": "chase", "name": "lincoln_ocean", "road": "Lincoln Boulevard", "nth": 0.55, "stats": true})
	out.append({"kind": "chase", "name": "route_a", "dist": 3600.0, "stats": true})
	out.append({"kind": "chase", "name": "route_b", "dist": 5200.0, "stats": true})
	out.append({"kind": "hero", "name": "hero_side_sun", "drop": 0, "offset": Vector3(2.7, 0.1, 0.0)})
	out.append({"kind": "hero", "name": "hero_rear_sun", "drop": 0, "offset": Vector3(1.4, 0.5, 2.6)})
	out.append({"kind": "hero", "name": "hero_side_shade", "road": "Washington Boulevard", "nth": 0.45, "offset": Vector3(2.7, 0.1, 0.0)})
	out.append({"kind": "hero", "name": "hero_rear_shade", "road": "Washington Boulevard", "nth": 0.45, "offset": Vector3(-1.4, 0.5, 2.6)})
	out.append({"kind": "free", "name": "main_post", "eye": _at(690.0, 233.0, 1.8), "target": _at(800.0, 170.0, 6.0), "stats": true})
	out.append({"kind": "free", "name": "mason_west", "eye": _at(380.0, -380.0, 2.2), "target": tower, "stats": true})
	out.append({"kind": "free", "name": "crissy_shore", "eye": _at(60.0, -500.0, 1.8), "target": _at(-1065.0, -1500.0, 90.0)})
	out.append({"kind": "free", "name": "marina_edge", "eye": _at(1250.0, -420.0, 2.0), "target": _at(1700.0, -250.0, 8.0)})
	out.append({"kind": "free", "name": "bridge_plaza", "eye": _at(-950.0, -1200.0, 6.0), "target": _at(-1080.0, -1900.0, 110.0)})
	out.append({"kind": "free", "name": "aerial_450", "eye": Vector3(900.0, 450.0, 900.0), "target": Vector3(-500.0, 0.0, -600.0), "stats": true})
	out.append({"kind": "free", "name": "aerial_bridge", "eye": Vector3(-300.0, 380.0, -250.0), "target": tower})
	return out
