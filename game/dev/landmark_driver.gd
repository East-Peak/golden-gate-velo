class_name LandmarkDriver
extends Node
## --landmarkshots=<dir> (windowed), with --place=sf and --landmarks=<way>: for each landmark and each of its
## views (far, near) it moves the bike to the view point, waits with a time limit until the tiles around are ready,
## puts the camera on the view (frame cut to the reference photo's aspect, field of view matching the photo's) and saves <dir>/<id>/<view>_<way>.png. It writes <dir>/capture_<way>.json: per frame
## the way asked and shown, the GLB's hash, the triangles drawn, the repo commit and the camera. A frame that could
## not be taken (tiles never ready) is recorded with an error and no file; scripts/landmark_sheet.py judges them.

const WAIT_TILES_S := 90.0
const SETTLE_FRAMES := 40
const VIEWS := ["far", "near"]
const SHEET_EXAGGERATION := 1.0  # photos show true proportions: the hill slider would stretch the bridge's towers 20 percent
const HEIGHT_HAZE := 0.0  # the marine haze lying below fog_height_m would veil every frame taken at the lagoon: a likeness sheet takes it away

var _ride: Node
var _dir: String
var _way: String
var _started := 0  # unix seconds the run began: a frame older than this is left from an earlier run


func configured(ride: Node, dir: String) -> LandmarkDriver:
	_ride = ride
	_dir = dir
	_way = _ride.world.landmark_way
	_ride.hud.visible = false
	_ride.bike.visible = false
	_ride.bike.enabled = false
	_ride.tuning.fog_height_density = HEIGHT_HAZE
	_ride.tuning.terrain_exaggeration = SHEET_EXAGGERATION
	_ride.tuning.sun_elevation_deg = Tuning.LANDMARK_SUN_ELEVATION_DEG
	_ride.tuning.emit_changed()
	_run.call_deferred()
	return self


func _run() -> void:
	_started = int(Time.get_unix_time_from_system())
	var world: WorldBuilder = _ride.world
	var geo := GeoLocal.new(world.meta.origin_lat, world.meta.origin_lon)
	var views := LandmarkView.load_all("res://data/landmarks/views.json", geo)
	var frames := []
	for spec in LandmarkSpec.load_all(Tuning.LANDMARKS_FILE):
		DirAccess.make_dir_recursive_absolute(_dir.path_join(spec.id))
		for kind in VIEWS:
			frames.append(await _frame(spec, kind, views[spec.id][kind]))
	var doc := {"way": _way, "commit": _commit(), "started": _started, "height_haze": HEIGHT_HAZE, "exaggeration": SHEET_EXAGGERATION, "building_draw_m": BuildingBatch.VISIBLE_M, "frames": frames}
	FileAccess.open(_dir.path_join("capture_%s.json" % _way), FileAccess.WRITE).store_string(JSON.stringify(doc, "\t"))
	print("LANDMARKS captured %d frames, way %s" % [frames.size(), _way])
	get_tree().quit()


func _frame(spec: LandmarkSpec, kind: String, view: LandmarkView) -> Dictionary:
	var world: WorldBuilder = _ride.world
	var report := world.landmarks.report(spec.id)
	var e: float = _ride.tuning.terrain_exaggeration
	var ready := await _stand(view.at)
	var ground := world.height_field.height_at(view.at.x, view.at.y)
	_ride.bike.place_at(view.at.x, view.at.y, deg_to_rad(view.heading_deg))
	var cam: ChaseCamera = _ride.camera
	var xf := view.camera_transform(ground, e)
	cam.fixed_view = xf
	cam.fov = view.vfov_deg()
	_ride.tuning.sun_azimuth_deg = view.sun_azimuth_deg()
	_ride.tuning.emit_changed()
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	var out := {"id": spec.id, "view": kind, "asked": report.asked, "shown": report.shown, "fallback": report.fallback,
		"unanswered": report.unanswered, "tiles_ready": ready, "camera": {"x": xf.origin.x, "y": xf.origin.y, "z": xf.origin.z,
		"heading_deg": view.heading_deg, "pitch_deg": view.pitch_deg, "hfov_deg": view.hfov_deg},
		"glb": "", "glb_sha256": "", "glb_bytes": 0, "beyond_building_draw": [], "triangles": _triangles(world.landmarks.node_of(spec.id), report.shown)}
	if report.shown != "plain":
		out.glb = spec.way_path(report.shown)
		out.glb_sha256 = FileAccess.get_sha256(out.glb)
		out.glb_bytes = FileAccess.get_file_as_bytes(out.glb).size()
	elif spec.plain_path == "":  # the tiles draw it, and buildings are not drawn past BuildingBatch.VISIBLE_M
		out.beyond_building_draw = spec.points_beyond(view.at, BuildingBatch.VISIBLE_M)
	var file := _dir.path_join(spec.id).path_join("%s_%s.png" % [kind, _way])
	if ready:
		var shot := get_viewport().get_texture().get_image()
		var width := view.crop_width(shot.get_width(), shot.get_height())
		shot.get_region(Rect2i((shot.get_width() - width) / 2, 0, width, shot.get_height())).save_png(file)
		out.file = file
	else:
		out.error = "tiles not ready within %.0f s" % WAIT_TILES_S
	return out


## Holds the streaming focus at p until every wanted tile is ready or the time limit passes.
func _stand(p: Vector2) -> bool:
	var streamer: TileStreamer = _ride.world.streamer
	var tuning: Tuning = _ride.tuning
	var plan := TileStreamPlan.new(tuning.tile_load_m, tuning.tile_lookahead_s, tuning.tile_unload_margin_m)
	var t0 := Time.get_ticks_msec()
	while (Time.get_ticks_msec() - t0) / 1000.0 < WAIT_TILES_S:
		streamer.focus = p
		streamer.focus_velocity = Vector2.ZERO
		await get_tree().process_frame
		if plan.wanted(streamer.grid, p, Vector2.ZERO).all(func(t: Vector2i) -> bool: return streamer.is_ready(t)):
			return true
	return false


## Triangles of the model or outlines drawn for the landmark; -1 when the plain way is the tiles' own geometry.
static func _triangles(node: Node3D, shown: String) -> int:
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if shown == "plain" and meshes.is_empty():
		return -1
	var n := 0
	for mi: MeshInstance3D in meshes:
		n += mi.mesh.get_faces().size() / 3
	return n


func _commit() -> String:
	var root := ProjectSettings.globalize_path("res://")
	var out := []
	OS.execute("git", ["-C", root, "rev-parse", "--short", "HEAD"], out)
	var dirty := []
	OS.execute("git", ["-C", root, "status", "--porcelain", "--untracked-files=no"], dirty)
	return str(out[0]).strip_edges() + ("+uncommitted" if str(dirty[0]).strip_edges() != "" else "")
