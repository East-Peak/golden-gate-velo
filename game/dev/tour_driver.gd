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
	if v.kind == "chase":
		cam.fixed_view = null
		if v.has("drop"):
			bike.teleport_to_drop(v.drop)
		else:
			var s: float = v.dist
			var p: Vector3 = _ride.world.route.point_at(s)
			bike.place_at(p.x, p.z, _ride.world.route.heading_at(s))
		bike.visual.debug = {}
	elif v.kind == "free":
		var e: Vector3 = v.eye
		var t: Vector3 = v.target
		cam.fixed_view = Transform3D(Basis.looking_at(t - e, Vector3.UP), e)
	elif v.kind == "side":
		cam.fixed_view = null
		bike.teleport_to_drop(v.drop)
		var origin := bike.global_position + Vector3(0, 0.85, 0)
		var right := bike.global_transform.basis.x
		var eye := origin + right * 2.7 + Vector3(0, 0.1, 0)
		bike.visual.debug = {"pose": "hoods_cruise", "crank": 0.5, "lean": 0.0}
		cam.fixed_view = Transform3D(Basis.looking_at(origin - eye, Vector3.UP), eye)


## A point `up` meters above the displayed ground at (x, z).
func _at(x: float, z: float, up: float) -> Vector3:
	var w: WorldBuilder = _ride.world
	return Vector3(x, w.visual_y(maxf(w.height_field.height_at(x, z), 0.0)) + up, z)


func _on_road(name_part: String, nth: float = 0.5) -> Vector3:
	var best: Array = []
	for road in _ride.world.route.roads:
		if str(road.name).contains(name_part) and road.points.size() > best.size():
			best = road.points
	if best.is_empty():
		return Vector3.ZERO
	var p: Array = best[int(best.size() * nth)]
	return Vector3(p[0], p[1], p[2])


func _building(name_part: String) -> Vector2:
	var list: Array = JSON.parse_string(FileAccess.get_file_as_string(_ride.world.data_dir.path_join("buildings.json")))
	for b in list:
		if str(b.name).contains(name_part):
			var c := Vector2.ZERO
			for p in b.footprint:
				c += Vector2(p[0], p[1])
			return c / b.footprint.size()
	return Vector2.ZERO


func _make_views() -> Array[Dictionary]:
	var tower := _at(-1065.0, -1654.0, 120.0)
	var out: Array[Dictionary] = []
	out.append({"kind": "chase", "name": "drop1_flat", "drop": 0, "stats": true})
	out.append({"kind": "chase", "name": "drop2_climb", "drop": 1, "stats": true})
	out.append({"kind": "chase", "name": "drop3_descent", "drop": 2, "stats": true})
	out.append({"kind": "chase", "name": "drop4_corners", "drop": 3, "stats": true})
	out.append({"kind": "free", "name": "mason_west", "eye": _at(380.0, -380.0, 2.2), "target": tower, "stats": true})
	out.append({"kind": "free", "name": "crissy_shore", "eye": _at(60.0, -500.0, 1.8), "target": _at(-1065.0, -1500.0, 90.0)})
	out.append({"kind": "chase", "name": "lincoln_climb", "dist": 1950.0})
	out.append({"kind": "free", "name": "bridge_plaza", "eye": _at(-1010.0, -1180.0, 9.0), "target": _at(-1080.0, -1900.0, 110.0)})
	var wash := _on_road("Washington", 0.5)
	out.append({"kind": "free", "name": "washington_forest", "eye": _at(wash.x, wash.z, 2.0), "target": _at(wash.x + 60.0, wash.z + 20.0, 6.0)})
	var club := _building("Officers' Club")
	var club_eye: RoadHit = _ride.world.route.nearest_road(club.x, club.y)
	out.append({"kind": "free", "name": "main_post", "eye": _at(club_eye.x - 30.0, club_eye.z + 30.0, 2.2), "target": _at(club.x, club.y, 7.0)})
	out.append({"kind": "free", "name": "aerial", "eye": Vector3(1700.0, 800.0, 1500.0), "target": Vector3(-500.0, 0.0, -450.0)})
	out.append({"kind": "free", "name": "aerial_bridge", "eye": Vector3(-300.0, 380.0, -250.0), "target": tower})
	out.append({"kind": "side", "name": "bike_side", "drop": 0})
	out.append({"kind": "chase", "name": "route_a", "dist": 3600.0})
	out.append({"kind": "chase", "name": "route_b", "dist": 5200.0})
	return out
