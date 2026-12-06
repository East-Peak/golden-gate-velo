class_name AccuracyDriver
extends Node
## --accuracy=<dir> (windowed): for every spot in <dir>/spots.json ({name, x, z, size_m, heading_deg},
## written by tools/ingest/accuracy.py) saves a straight-down orthographic view of the same square
## the NAIP crop shows (north up) as top_<name>.png, and a rider-eye view from the nearest road point,
## facing heading_deg, as eye_<name>.png. Waits for the whole world to be meshed first.

const SETTLE_FRAMES := 20
const TOP_ALTITUDE_M := 400.0
const EYE_UP_M := 1.6
const EYE_AHEAD_M := 60.0

var _ride: Node
var _dir: String


func configured(ride: Node, dir: String) -> AccuracyDriver:
	_ride = ride
	_dir = dir
	run.call_deferred()
	return self


func run() -> void:
	var spots: Variant = JSON.parse_string(FileAccess.get_file_as_string(_dir.path_join("spots.json")))
	var w: WorldBuilder = _ride.world
	if not w.world_done:
		await w.world_complete
	var bike: BikeController = _ride.bike
	var cam: ChaseCamera = _ride.camera
	bike.enabled = false
	_ride.hud.visible = false
	for s: Dictionary in spots:
		bike.visible = false
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = s.size_m
		var eye := Vector3(s.x, TOP_ALTITUDE_M, s.z)
		cam.fixed_view = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), eye)  # looking down, north (-z) up
		await _shoot("top_%s.png" % s.name)
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		var hit := w.route.nearest_road(s.x, s.z)
		var at := Vector2(s.x, s.z) if hit == null else Vector2(hit.x, hit.z)
		var h := deg_to_rad(float(s.heading_deg))
		var fwd := Vector2(sin(h), -cos(h))
		var ground := w.visual_y(maxf(w.height_field.height_at(at.x, at.y), 0.0))
		var target := at + fwd * EYE_AHEAD_M
		var e := Vector3(at.x, ground + EYE_UP_M, at.y)
		var t := Vector3(target.x, w.visual_y(maxf(w.height_field.height_at(target.x, target.y), 0.0)) + EYE_UP_M, target.y)
		cam.fixed_view = Transform3D(Basis.looking_at(t - e, Vector3.UP), e)
		await _shoot("eye_%s.png" % s.name)
	print("ACCURACY saved to ", _dir)
	get_tree().quit()


func _shoot(file: String) -> void:
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_dir.path_join(file))
