class_name LandmarkView
extends RefCounted
## One sheet view of a landmark: where the camera stands (lat/lon, so the local point), how high above the
## ground, which way it looks (compass heading clockwise from north, pitch up) and the reference photo's field of view.

var at := Vector2.ZERO  # local x east, z south
var eye_m := 1.7
var heading_deg := 0.0
var pitch_deg := 0.0
var hfov_deg := 40.0
var aspect := 1.5  # the photo's width over height: the frame is cut to it
var eye_true_m := -1.0  # a true height over the datum for the eye (drawn times the slider); -1: eye_m over the ground
var photo := ""  # the reference photo's file name in ~/assets-src/landmarks/manifest.json


static func from_dict(d: Dictionary, geo: GeoLocal) -> LandmarkView:
	var v := LandmarkView.new()
	v.at = geo.to_local(float(d.lat), float(d.lon))
	v.eye_m = float(d.eye_m)
	v.heading_deg = float(d.heading_deg)
	v.pitch_deg = float(d.pitch_deg)
	v.hfov_deg = float(d.hfov_deg)
	v.aspect = float(d.aspect)
	v.eye_true_m = float(d.get("eye_true_m", -1.0))
	v.photo = str(d.photo)
	return v


## {landmark id: {"far": LandmarkView, "near": LandmarkView}}; {} if the file is missing.
static func load_all(path: String, geo: GeoLocal) -> Dictionary:
	var out := {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if data is Dictionary:
		for id in data.landmarks:
			out[id] = {}
			for kind in data.landmarks[id]:
				out[id][kind] = from_dict(data.landmarks[id][kind], geo)
	return out


## The camera: at the eye over the ground (true height ground_y, drawn times e), looking along the heading.
func camera_transform(ground_y: float, e: float) -> Transform3D:
	var h := deg_to_rad(heading_deg)
	var p := deg_to_rad(pitch_deg)
	var forward := Vector3(sin(h) * cos(p), sin(p), -cos(h) * cos(p))
	var eye := Vector3(at.x, eye_true_m * e if eye_true_m >= 0.0 else ground_y * e + eye_m, at.y)
	return Transform3D(Basis(), eye).looking_at(eye + forward, Vector3.UP)


## The vertical field of a frame of the photo's aspect that has the photo's horizontal field.
func vfov_deg() -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(hfov_deg) * 0.5) / aspect))


## Width in pixels of the centered cut of a width x height window that has the photo's aspect (the window is never narrower).
func crop_width(width: int, height: int) -> int:
	return mini(width, roundi(height * aspect))


## Sun azimuth (the Tuning convention) that lights the view from behind the camera, offset to one side:
## looking into the sun leaves every face in shadow and the sky white, which no photo of a landmark has.
func sun_azimuth_deg() -> float:
	return fposmod(Tuning.LANDMARK_SUN_OFFSET_DEG - heading_deg, 360.0)
