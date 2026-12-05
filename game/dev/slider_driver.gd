class_name SliderDriver
extends Node
## --sliders=<dir> (windowed): changes each Look slider at runtime on a frozen scene, saves a
## picture per value and prints how much the picture moved (mean absolute difference, 0..255),
## then aims the camera straight at the sun for a few elevation/azimuth pairs and checks that the
## sky shader's disc sits at the image center. Pictures are saved so floating or sinking objects
## can be judged by eye. Run with: godot --path . --resolution 1440x900 -- --sliders=<dir>

const SETTLE_FRAMES := 10
const COMPARE_SIZE := Vector2i(160, 100)
const MIN_VISIBLE_DIFF := 0.4
const DISC_RED_MIN := 0.9
## {prop, values}: the first value is the reference picture.
const CASES := [
	{"prop": "outline_strength", "values": [0.75, 0.0]},
	{"prop": "outline_width", "values": [1.25, 4.0]},
	{"prop": "band_count", "values": [5.0, 2.0]},
	{"prop": "band_softness", "values": [0.0, 0.5]},
	{"prop": "fog_density", "values": [0.00011, 0.002]},
	{"prop": "saturation", "values": [1.12, 0.3]},
	{"prop": "contrast", "values": [1.05, 1.5]},
	{"prop": "exposure", "values": [0.8, 1.6]},
	{"prop": "sun_elevation_deg", "values": [24.0, 60.0]},
	{"prop": "sun_azimuth_deg", "values": [285.0, 120.0]},
	{"prop": "terrain_exaggeration", "values": [1.2, 1.0, 1.5]},
]
const SUNS := [Vector2(24.0, 285.0), Vector2(55.0, 120.0), Vector2(8.0, 20.0), Vector2(80.0, 200.0)]  # elevation, azimuth
const SUN_EYE_UP_M := 30.0
const FLAT_DROP := 0

var _ride: Node
var _dir: String


func configured(ride: Node, dir: String) -> SliderDriver:
	_ride = ride
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	run.call_deferred()
	return self


func run() -> void:
	var bike: BikeController = _ride.bike
	var tuning: Tuning = _ride.tuning
	_ride.hud.visible = false
	bike.teleport_to_drop(FLAT_DROP)  # the bike stays live (no input, so it stands): it re-seats itself on the ground as the exaggeration moves
	var failures := 0
	for c in CASES:
		var reference: Image = null
		var original: float = tuning.get(c.prop)
		for v in c.values:
			tuning.set(c.prop, v)
			tuning.emit_changed()
			var img := await _shot("%s_%s" % [c.prop, str(v)])
			if reference == null:
				reference = img
				continue
			var diff := _mean_diff(reference, img)
			var moved := diff >= MIN_VISIBLE_DIFF
			failures += 0 if moved else 1
			print("SLIDER %s %s -> %s: picture moved %.2f %s" % [c.prop, str(c.values[0]), str(v), diff, "ok" if moved else "NO RESPONSE"])
		tuning.set(c.prop, original)
		tuning.emit_changed()
	failures += await _check_sun_disc(tuning)
	print("SLIDERS %s" % ("all respond" if failures == 0 else "%d failed" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Looks along the direction to the sun from above the bike: the disc must be what is at the center.
func _check_sun_disc(tuning: Tuning) -> int:
	var cam: ChaseCamera = _ride.camera
	var failures := 0
	var eye: Vector3 = _ride.bike.global_position + Vector3.UP * SUN_EYE_UP_M
	for s in SUNS:
		tuning.sun_elevation_deg = s.x
		tuning.sun_azimuth_deg = s.y
		tuning.emit_changed()
		var to_sun: Vector3 = _ride.world.look_rig.sun.transform.basis.z
		var up := Vector3.UP if absf(to_sun.y) < 0.95 else Vector3.FORWARD
		cam.fixed_view = Transform3D(Basis.looking_at(to_sun, up), eye)
		var img := await _shot("sun_%d_%d" % [s.x, s.y])
		var center := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
		var ok := center.r >= DISC_RED_MIN and center.g >= DISC_RED_MIN
		failures += 0 if ok else 1
		print("SUN elevation %d azimuth %d: center pixel %s %s" % [s.x, s.y, center.to_html(false), "disc" if ok else "NOT THE DISC"])
	cam.fixed_view = null
	return failures


func _shot(label: String) -> Image:
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [_dir, label])
	return img


static func _mean_diff(a: Image, b: Image) -> float:
	var x := a.duplicate() as Image
	var y := b.duplicate() as Image
	x.resize(COMPARE_SIZE.x, COMPARE_SIZE.y)
	y.resize(COMPARE_SIZE.x, COMPARE_SIZE.y)
	var total := 0.0
	for j in COMPARE_SIZE.y:
		for i in COMPARE_SIZE.x:
			var p := x.get_pixel(i, j)
			var q := y.get_pixel(i, j)
			total += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)
	return total / (COMPARE_SIZE.x * COMPARE_SIZE.y * 3.0) * 255.0
