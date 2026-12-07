class_name LandmarkView
extends RefCounted
## One sheet view of a landmark: where the camera stands (lat/lon, so the local point), how high above the
## ground, which way it looks (compass heading clockwise from north, pitch up) and the reference photo's field of view.

var at := Vector2.ZERO  # local x east, z south
var eye_m := 1.7
var heading_deg := 0.0
var pitch_deg := 0.0
var hfov_deg := 40.0
var photo := ""  # the reference photo's file name in ~/assets-src/landmarks/manifest.json


static func from_dict(d: Dictionary, geo: GeoLocal) -> LandmarkView:
	var v := LandmarkView.new()
	v.at = geo.to_local(float(d.lat), float(d.lon))
	v.eye_m = float(d.eye_m)
	v.heading_deg = float(d.heading_deg)
	v.pitch_deg = float(d.pitch_deg)
	v.hfov_deg = float(d.hfov_deg)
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
	var eye := Vector3(at.x, ground_y * e + eye_m, at.y)
	return Transform3D(Basis(), eye).looking_at(eye + forward, Vector3.UP)


func vfov_deg(aspect: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(hfov_deg) * 0.5) / aspect))
